import Foundation
import os

/// One atomic file per note. The position preserves insertion order, including when timestamps tie.
final class NotesFiles: Sendable {
    struct Record: Codable, Sendable {
        let position: Int
        let note: Note
    }

    enum Change: Sendable {
        case save(Record)
        case delete
    }

    private enum Migration: Sendable {
        case valid([Record])
        case unreadable
    }

    private struct Pending {
        var changes: [Note.ID: Change] = [:]
        var migration: Migration?
        var scheduled = false
        var hasEnqueued = false
    }

    private let directory: URL
    private let recordsDirectory: URL
    private let legacyFile: URL
    private let queue = DispatchQueue(label: "io.github.sickpancake.PancakeNotch.notes", qos: .utility)
    private let pending = OSAllocatedUnfairLock(initialState: Pending())
    private let loaded = OSAllocatedUnfairLock<[Record]?>(initialState: nil)
    private let logger = Logger(subsystem: "io.github.sickpancake.PancakeNotch", category: "notes")

    init(directory: URL) {
        self.directory = directory
        recordsDirectory = directory.appending(path: "records", directoryHint: .isDirectory)
        legacyFile = directory.appending(path: "notes.json", directoryHint: .notDirectory)
    }

    func load(seed: [Note]) -> [Record] {
        var records: [Record] = []
        do {
            let files = try FileManager.default.contentsOfDirectory(at: recordsDirectory, includingPropertiesForKeys: nil)
            records = files.compactMap(loadRecord).sorted { $0.position < $1.position }
        } catch let error as CocoaError where Self.isMissing(error) {
            do {
                let notes = try JSONDecoder().decode([Note].self, from: Data(contentsOf: legacyFile))
                records = Self.positioned(notes)
                let original = records
                pending.withLock { $0.migration = .valid(original) }
            } catch let error as CocoaError where Self.isMissing(error) {
                // A new store has no legacy file.
            } catch {
                logger.error("Notes couldn't be read: \(error.localizedDescription, privacy: .public)")
                pending.withLock { $0.migration = .unreadable }
            }
        } catch {
            logger.error("Notes couldn't be read: \(error.localizedDescription, privacy: .public)")
        }
        guard !seed.isEmpty else { return records }
        let seeded = Self.positioned(seed)
        pending.withLock { [records] state in
            for record in records { state.changes[record.note.id] = .delete }
            for record in seeded { state.changes[record.note.id] = .save(record) }
        }
        return seeded
    }

    private static func positioned(_ notes: [Note]) -> [Record] {
        notes.enumerated().map { Record(position: $0.offset, note: $0.element) }
    }

    private func loadRecord(_ file: URL) -> Record? {
        guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
              file.lastPathComponent == recordName(id) else { return nil }
        do {
            let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file))
            if record.note.id == id, record.position >= 0, record.position < Int.max / 2 { return record }
            logger.error("A saved note has invalid metadata and was left in place")
        } catch {
            logger.error("A saved note couldn't be read and was left in place: \(error.localizedDescription, privacy: .public)")
        }
        return nil
    }

    func loadAsync(seed: [Note], completion: @escaping @Sendable ([Record]) -> Void) {
        queue.async {
            let records = self.load(seed: seed)
            self.loaded.withLock { $0 = records }
            completion(records)
        }
    }

    func waitForLoad() -> [Record] {
        queue.sync {
            loaded.withLock { records in
                let result = records ?? []
                records = nil
                return result
            }
        }
    }

    func enqueue(_ changes: [Note.ID: Change]) {
        let start = pending.withLock { state in
            state.hasEnqueued = true
            state.changes.merge(changes) { _, latest in latest }
            guard !state.scheduled else { return false }
            state.scheduled = true
            return true
        }
        if start { queue.async { self.drain() } }
    }

    func waitForWrites() {
        guard pending.withLock({ $0.scheduled || ($0.hasEnqueued && !$0.changes.isEmpty) }) else { return }
        // Retry any failed batch on the writer, then wait without doing any file work on the caller.
        queue.async { self.drain() }
        queue.sync {}
    }

    private func drain() {
        while true {
            let (batch, migration) = pending.withLock { state in
                if state.changes.isEmpty { state.scheduled = false }
                let batch = state.changes
                state.changes = [:]
                return (batch, state.migration)
            }
            guard !batch.isEmpty else { return }
            let failed = write(batch, migration: migration)
            if failed.isEmpty {
                if migration != nil { pending.withLock { $0.migration = nil } }
                continue
            }
            let retry = pending.withLock { state in
                // A newer edit or delete supersedes a failed write for the same note.
                let retry = !state.changes.isEmpty
                state.changes.merge(failed) { latest, _ in latest }
                state.scheduled = retry
                return retry
            }
            if !retry { return }
        }
    }

    private func write(_ batch: [Note.ID: Change], migration: Migration?) -> [Note.ID: Change] {
        let encoder = JSONEncoder()
        do {
            if let migration {
                try migrate(migration, applying: batch, encoder: encoder)
                return [:]
            }
            try FileManager.default.createDirectory(at: recordsDirectory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            logger.error("Notes couldn't be saved: \(error.localizedDescription, privacy: .public)")
            return batch
        }

        var failed: [Note.ID: Change] = [:]
        for (id, change) in batch {
            let file = recordsDirectory.appending(path: recordName(id))
            do {
                switch change {
                case .save(let record): try encoder.encode(record).write(to: file, options: .atomic)
                case .delete: try removeIfPresent(file)
                }
            } catch {
                logger.error("A note couldn't be saved: \(error.localizedDescription, privacy: .public)")
                failed[id] = change
            }
        }
        return failed
    }

    private func migrate(_ legacy: Migration, applying batch: [Note.ID: Change], encoder: JSONEncoder) throws {
        let files = FileManager.default
        let staging = directory.appending(path: ".notes-migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }

        var changes = batch
        if case .valid(let records) = legacy {
            for record in records where changes[record.note.id] == nil {
                changes[record.note.id] = .save(record)
            }
        }
        for (id, change) in changes {
            if case .save(let record) = change {
                try encoder.encode(record).write(to: staging.appending(path: recordName(id)))
            }
        }
        if case .unreadable = legacy {
            let backup = directory.appending(path: "notes-unreadable-\(UUID().uuidString).json")
            do { try files.moveItem(at: legacyFile, to: backup) }
            catch let error as CocoaError where Self.isMissing(error) {}
        }
        // Publishing the directory in one rename keeps a partial import from hiding the original.
        try files.moveItem(at: staging, to: recordsDirectory)
        if case .valid = legacy {
            do { try removeIfPresent(legacyFile) }
            catch {
                logger.error("The migrated Notes file couldn't be removed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func recordName(_ id: Note.ID) -> String { "\(id.uuidString).json" }

    private func removeIfPresent(_ url: URL) throws {
        do { try FileManager.default.removeItem(at: url) }
        catch let error as CocoaError where Self.isMissing(error) {}
    }

    private static func isMissing(_ error: CocoaError) -> Bool {
        error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile
    }
}
