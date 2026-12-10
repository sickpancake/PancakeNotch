import Foundation
import Observation

/// What happened to a note, for Learn and the statistics.
public enum NotesEvent: Equatable, Sendable {
    case created(Note.Source)
    case edited
    case pinned
    case unpinned
    case deleted
    case restored
}

/// The user's notes, saved as JSON in `~/Library/Application Support/PancakeNotch/Notes`. Practice
/// copies keep theirs in memory only.
@MainActor
@Observable
public final class NotesStore {
    /// The most notes kept; adding one more is refused so nothing is dropped silently.
    public static let capacity = 500

    public private(set) var notes: [Note] = []
    /// The note deleted last, until Undo brings it back or another note is deleted.
    public private(set) var lastDeleted: Note?
    /// True while persisted notes are being decoded off the main actor.
    public private(set) var isLoading = false

    /// `~/Library/Application Support/PancakeNotch/Notes`, or in testing builds `PANCAKENOTCH_NOTES_DIR`.
    public static var defaultDirectory: URL {
        #if PANCAKENOTCH_INTERNAL_TESTING
        if let path = ProcessInfo.processInfo.environment["PANCAKENOTCH_NOTES_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "PancakeNotch/Notes", directoryHint: .isDirectory)
    }

    /// Where the notes are saved; nil keeps them in memory (practice, snapshots).
    public let directory: URL?
    @ObservationIgnored public var onEvent: ((NotesEvent) -> Void)?
    /// Also told after every change: each Notes module showing this store.
    @ObservationIgnored private var observers: [ObjectIdentifier: () -> Void] = [:]
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private let files: NotesFiles?
    @ObservationIgnored private var positions: [Note.ID: Int] = [:]
    @ObservationIgnored private var nextPosition = 0

    public init(directory: URL? = NotesStore.defaultDirectory, notes: [Note] = [],
                loadAsynchronously: Bool = false, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory = directory
        self.clock = now
        files = directory.map(NotesFiles.init)
        if let files {
            if loadAsynchronously {
                isLoading = true
                files.loadAsync(seed: notes) { records in
                    Task { @MainActor [weak self] in
                        self?.finishLoading(records)
                    }
                }
            } else {
                let records = files.load(seed: notes)
                self.notes = records.map(\.note)
                for record in records { positions[record.note.id] = record.position }
                nextPosition = (records.last?.position ?? -1) + 1
            }
        } else {
            self.notes = notes
        }
    }

    /// Drains queued saves and retries failed writes before the app quits.
    public func waitForWrites() {
        guard let files else { return }
        if isLoading {
            finishLoading(files.waitForLoad())
        }
        files.waitForWrites()
    }

    private func finishLoading(_ records: [NotesFiles.Record]) {
        guard isLoading else { return }
        isLoading = false
        var loadedNotes = records.map(\.note)
        let loadedIDs = Set(loadedNotes.map(\.id))
        for record in records { positions[record.note.id] = record.position }
        nextPosition = (records.last?.position ?? -1) + 1

        // Preserve any notes created or imported while the initial load was in flight.
        let pendingNotes = self.notes.filter { !loadedIDs.contains($0.id) }
        var changes: [Note.ID: NotesFiles.Change] = [:]
        for note in pendingNotes {
            let position = nextPosition
            nextPosition += 1
            positions[note.id] = position
            changes[note.id] = .save(.init(position: position, note: note))
            loadedNotes.append(note)
        }
        self.notes = loadedNotes
        if !changes.isEmpty { files?.enqueue(changes) }
        notifyObservers()
    }

    /// An in-memory store with a few notes, for practice copies and snapshots.
    public static func practice(now: Date = Date()) -> NotesStore {
        let day: TimeInterval = 86_400
        let notes = [
            Note(text: String(localized: "Groceries\nEggs, flour, maple syrup, blueberries"),
                 created: now - 2 * day, modified: now - 3600, isPinned: true),
            Note(text: String(localized: "Weekend pancake ideas\nTry the new pancake place, call Sam"),
                 created: now - day, modified: now - 5 * 3600),
            Note(text: String(localized: "Meeting notes.txt\nShip the beta on Friday. Ask about the icons."),
                 created: now - 3 * day, modified: now - 3 * day, source: .shelf(fileName: "Meeting notes.txt"))
        ]
        return NotesStore(directory: nil, notes: notes, now: { now })
    }

    /// The store's clock (fixed in practice copies and snapshots).
    public var now: Date { clock() }

    public var isFull: Bool { notes.count >= Self.capacity }
    public var pinnedCount: Int { notes.lazy.filter(\.isPinned).count }

    public func note(_ id: Note.ID) -> Note? {
        notes.first { $0.id == id }
    }

    /// The notes in the chosen order, pinned ones first.
    public func sorted(_ sort: NotesSort) -> [Note] {
        notes.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            switch sort {
            case .recentlyEdited: return a.modified > b.modified
            case .newestFirst: return a.created > b.created
            case .oldestFirst: return a.created < b.created
            }
        }
    }

    /// Adds a note. Empty text makes an empty note only when typed (you're about to write in it).
    @discardableResult
    public func add(_ text: String = "", source: Note.Source = .typed) -> Note? {
        guard !isFull else { return nil }
        let cleaned = text.replacingOccurrences(of: "\r\n", with: "\n")
        if source != .typed, cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        let note = Note(text: cleaned, created: clock(), source: source)
        notes.append(note)
        save(note, appending: true)
        onEvent?(.created(source))
        return note
    }

    /// Adds several notes made from dropped text, as many as fit. Returns how many were added.
    @discardableResult
    public func add(_ texts: [(text: String, source: Note.Source)]) -> Int {
        texts.reduce(0) { count, item in add(item.text, source: item.source) == nil ? count : count + 1 }
    }

    public func update(_ id: Note.ID, text: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].modified = clock()
        save(notes[index])
        onEvent?(.edited)
    }

    public func togglePin(_ id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
        save(notes[index])
        onEvent?(notes[index].isPinned ? .pinned : .unpinned)
    }

    public func delete(_ id: Note.ID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let note = notes.remove(at: index)
        // An empty note leaves nothing to undo.
        lastDeleted = note.isEmpty ? lastDeleted : note
        removeSavedNotes([id])
        onEvent?(.deleted)
    }

    /// Brings back the note deleted last.
    public func undoDelete() {
        guard let note = lastDeleted, !isFull else { return }
        lastDeleted = nil
        notes.append(note)
        save(note, appending: true)
        onEvent?(.restored)
    }

    /// Forgets the deleted note (the Undo offer ends).
    public func clearUndo() {
        lastDeleted = nil
    }

    /// Removes notes left empty (a new note closed without writing in it).
    public func removeEmpty(except keep: Note.ID? = nil) {
        var removed: [Note.ID] = []
        notes.removeAll { note in
            guard note.id != keep, note.isEmpty else { return false }
            removed.append(note.id)
            return true
        }
        if !removed.isEmpty { removeSavedNotes(removed) }
    }

    public func observe(_ owner: AnyObject, _ handler: @escaping () -> Void) {
        observers[ObjectIdentifier(owner)] = handler
    }

    public func stopObserving(_ owner: AnyObject) {
        observers[ObjectIdentifier(owner)] = nil
    }

    private func save(_ note: Note, appending: Bool = false) {
        if let files, !isLoading {
            if appending {
                positions[note.id] = nextPosition
                nextPosition += 1
            }
            if let position = positions[note.id] {
                files.enqueue([note.id: .save(.init(position: position, note: note))])
            }
        }
        notifyObservers()
    }

    private func removeSavedNotes(_ ids: [Note.ID]) {
        if let files, !isLoading {
            var changes: [Note.ID: NotesFiles.Change] = [:]
            for id in ids {
                positions[id] = nil
                changes[id] = .delete
            }
            files.enqueue(changes)
        }
        notifyObservers()
    }

    private func notifyObservers() {
        for handler in observers.values { handler() }
    }
}
