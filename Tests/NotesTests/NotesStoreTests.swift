import Foundation
import Testing
@testable import NotesCore

@MainActor
struct NotesStoreTests {
    final class Clock: @unchecked Sendable {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    let clock = Clock()

    func makeStore(directory: URL? = nil) -> NotesStore {
        let clock = clock
        return NotesStore(directory: directory, now: { clock.now })
    }

    func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "NotesTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @Test func addingEditingAndDeletingANote() {
        let store = makeStore()
        var events: [NotesEvent] = []
        store.onEvent = { events.append($0) }
        let note = store.add("Buy syrup")
        #expect(store.notes.count == 1)
        clock.now += 60
        store.update(note!.id, text: "Buy maple syrup\nThe dark one")
        #expect(store.note(note!.id)?.title == "Buy maple syrup")
        #expect(store.note(note!.id)?.preview == "The dark one")
        #expect(store.note(note!.id)?.modified == clock.now)
        store.delete(note!.id)
        #expect(store.notes.isEmpty)
        #expect(store.lastDeleted?.id == note!.id)
        store.undoDelete()
        #expect(store.notes.first?.text == "Buy maple syrup\nThe dark one")
        #expect(store.lastDeleted == nil)
        #expect(events == [.created(.typed), .edited, .deleted, .restored])
    }

    @Test func droppedTextMustHaveWords() {
        let store = makeStore()
        #expect(store.add("  \n ", source: .dropped) == nil)
        #expect(store.add("", source: .typed) != nil)
        #expect(store.add("Hello\r\nworld", source: .shelf(fileName: "a.txt"))?.text == "Hello\nworld")
    }

    @Test func emptyNotesAreCleanedUpButNotTheOneBeingWritten() {
        let store = makeStore()
        let keep = store.add()!
        store.add()
        store.add("Words")
        store.removeEmpty(except: keep.id)
        #expect(store.notes.count == 2)
        #expect(store.note(keep.id) != nil)
    }

    @Test func deletingAnEmptyNoteKeepsTheEarlierUndo() {
        let store = makeStore()
        let words = store.add("Words")!
        store.delete(words.id)
        store.delete(store.add()!.id)
        #expect(store.lastDeleted?.id == words.id)
    }

    @Test func pinnedNotesComeFirstInEveryOrder() {
        let store = makeStore()
        let first = store.add("First")!
        clock.now += 10
        let second = store.add("Second")!
        clock.now += 10
        let third = store.add("Third")!
        clock.now += 10
        store.update(first.id, text: "First, edited")
        store.togglePin(second.id)
        #expect(store.sorted(.recentlyEdited).map(\.id) == [second.id, first.id, third.id])
        #expect(store.sorted(.newestFirst).map(\.id) == [second.id, third.id, first.id])
        #expect(store.sorted(.oldestFirst).map(\.id) == [second.id, first.id, third.id])
        #expect(store.pinnedCount == 1)
    }

    @Test func aFullStoreRefusesNewNotes() {
        let store = makeStore()
        for index in 0..<NotesStore.capacity { store.add("Note \(index)") }
        #expect(store.isFull)
        #expect(store.add("One more") == nil)
        #expect(store.add([("A", .dropped), ("B", .dropped)]) == 0)
    }

    @Test func notesAreSavedAndReadBack() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(directory: directory)
        let note = store.add("Keep me", source: .shelf(fileName: "Keep.txt"))!
        store.togglePin(note.id)
        store.waitForWrites()
        let reopened = makeStore(directory: directory)
        #expect(reopened.notes == store.notes)
        #expect(reopened.notes.first?.isPinned == true)
    }

    @Test func anUnreadableFileIsKeptAside() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let invalid = Data("not json".utf8)
        try invalid.write(to: directory.appending(path: "notes.json"))
        let store = makeStore(directory: directory)
        #expect(store.notes.isEmpty)
        store.add("New")
        store.waitForWrites()
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let backup = try #require(files.first { $0.lastPathComponent.hasPrefix("notes-unreadable-") })
        #expect(try Data(contentsOf: backup) == invalid)
        #expect(makeStore(directory: directory).notes.map(\.text) == ["New"])
    }

    @Test func legacyNotesMigrateInOrderAndSubsequentEditsWriteOnlyOneNote() throws {
        let directory = temporaryDirectory()
        let files = FileManager.default
        defer { try? files.removeItem(at: directory) }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacy = directory.appending(path: "notes.json")
        let notes = (0..<NotesStore.capacity).map { index in
            Note(text: "\(index) " + String(repeating: "A", count: 8_331), created: clock.now,
                 isPinned: index.isMultiple(of: 2), source: .shelf(fileName: "Note.txt"))
        }
        try JSONEncoder().encode(notes).write(to: legacy)
        let store = makeStore(directory: directory)
        #expect(store.notes == notes)

        let changed = try #require(notes.last)
        store.update(changed.id, text: "First edit after upgrading")
        store.waitForWrites()
        #expect(makeStore(directory: directory).notes == store.notes)
        #expect(!files.fileExists(atPath: legacy.path))

        let untouched = recordURL(for: notes[0], in: directory)
        try files.setAttributes([.modificationDate: clock.now], ofItemAtPath: untouched.path)
        store.update(changed.id, text: "Final edit 👋🏽")
        store.waitForWrites()
        let attributes = try files.attributesOfItem(atPath: untouched.path)
        #expect(attributes[.modificationDate] as? Date == clock.now)
        #expect(makeStore(directory: directory).notes == store.notes)
    }

    @Test func pinDeleteUndoAndEmptyCleanupPersistInOrder() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(directory: directory)
        let restored = try #require(store.add("Restore me"))
        let deleted = try #require(store.add("Delete me"))
        let remaining = try #require(store.add("Keep me"))
        let empty = try #require(store.add())

        store.update(restored.id, text: "Restore my edit")
        store.togglePin(restored.id)
        store.delete(restored.id)
        store.undoDelete()
        store.togglePin(deleted.id)
        store.delete(deleted.id)
        store.removeEmpty()
        store.waitForWrites()

        let reopened = makeStore(directory: directory)
        #expect(reopened.notes.map(\.id) == [remaining.id, restored.id])
        #expect(reopened.note(restored.id)?.text == "Restore my edit")
        #expect(reopened.note(restored.id)?.isPinned == true)
        #expect(reopened.note(deleted.id) == nil)
        #expect(reopened.note(empty.id) == nil)
    }

    @Test func failedWritesKeepTheLatestEditForRetry() throws {
        let directory = temporaryDirectory()
        let files = FileManager.default
        defer { try? files.removeItem(at: directory) }
        let store = makeStore(directory: directory)
        let note = try #require(store.add("Original"))
        store.waitForWrites()

        let record = recordURL(for: note, in: directory)
        let original = try Data(contentsOf: record)
        try files.removeItem(at: record)
        try files.createDirectory(at: record, withIntermediateDirectories: false)
        let obstruction = record.appending(path: "obstruction")
        try Data().write(to: obstruction)

        store.update(note.id, text: "First attempt")
        store.waitForWrites()
        store.update(note.id, text: "Latest edit")
        store.togglePin(note.id)
        let unrelated = try #require(store.add("Another note"))
        store.waitForWrites()
        #expect(files.fileExists(atPath: obstruction.path))
        #expect(makeStore(directory: directory).notes == [unrelated])

        try files.removeItem(at: record)
        try original.write(to: record)
        store.waitForWrites()
        #expect(makeStore(directory: directory).notes == store.notes)
    }

    @Test func anInterruptedMigrationLeavesLegacyNotesForRetry() throws {
        let directory = temporaryDirectory()
        let files = FileManager.default
        defer { try? files.removeItem(at: directory) }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacy = directory.appending(path: "notes.json")
        let note = Note(text: "Keep until migration succeeds", created: clock.now)
        let original = try JSONEncoder().encode([note])
        try original.write(to: legacy)
        let store = makeStore(directory: directory)

        let obstruction = directory.appending(path: "records")
        try Data().write(to: obstruction)
        store.update(note.id, text: "Persist the latest edit")
        store.waitForWrites()
        #expect(try Data(contentsOf: legacy) == original)

        try files.removeItem(at: obstruction)
        store.waitForWrites()
        #expect(makeStore(directory: directory).notes == store.notes)
        #expect(!files.fileExists(atPath: legacy.path))
    }

    @Test func aDamagedRecordDoesNotHideOtherNotesOrGetOverwritten() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(directory: directory)
        let damaged = try #require(store.add("Damaged"))
        let good = try #require(store.add("Good"))
        store.waitForWrites()
        let record = recordURL(for: damaged, in: directory)
        let invalid = Data("invalid record".utf8)
        try invalid.write(to: record)

        let reopened = makeStore(directory: directory)
        #expect(reopened.notes == [good])
        reopened.update(good.id, text: "Still editable")
        reopened.waitForWrites()
        #expect(try Data(contentsOf: record) == invalid)
        #expect(makeStore(directory: directory).notes == reopened.notes)
    }

    @Test func asyncLoadPublishesSavedNotesAndPreservesNotesAddedDuringLoading() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let seed = makeStore(directory: directory)
        let savedA = try #require(seed.add("Saved A"))
        let savedB = try #require(seed.add("Saved B"))
        seed.waitForWrites()

        let store = NotesStore(directory: directory, loadAsynchronously: true, now: { clock.now })
        #expect(store.isLoading)
        var observerCalls = 0
        let token = NSObject()
        store.observe(token) { observerCalls += 1 }

        // First-note creation and Shelf import arriving before background decoding finishes.
        let typed = try #require(store.add("Typed during load"))
        let imported = try #require(store.add("From shelf", source: .shelf(fileName: "clip.txt")))

        for _ in 0..<200 where store.isLoading {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!store.isLoading)
        #expect(observerCalls >= 3)
        #expect(store.notes.map(\.id) == [savedA.id, savedB.id, typed.id, imported.id])

        store.waitForWrites()
        #expect(makeStore(directory: directory).notes.map(\.id) == [savedA.id, savedB.id, typed.id, imported.id])
    }

    @Test func asyncLoadRecoversFromUnreadableLegacyFile() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacy = directory.appending(path: "notes.json")
        try Data("not json".utf8).write(to: legacy)

        let store = NotesStore(directory: directory, loadAsynchronously: true, now: { clock.now })
        let fresh = try #require(store.add("Fresh after corrupt"))
        store.waitForWrites()

        #expect(!store.isLoading)
        #expect(store.notes == [fresh])
        let entries = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(entries.contains { $0.hasPrefix("notes-unreadable-") })
        #expect(makeStore(directory: directory).notes == [fresh])
    }

    private func recordURL(for note: Note, in directory: URL) -> URL {
        directory.appending(path: "records/\(note.id.uuidString).json")
    }

    @Test func textFilesAreReadAsNoteText() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let text = directory.appending(path: "Plan.txt")
        try Data("Plan\nStep one".utf8).write(to: text)
        let empty = directory.appending(path: "Empty.txt")
        try Data("  ".utf8).write(to: empty)
        let big = directory.appending(path: "Big.txt")
        try Data(repeating: 65, count: NotesImport.maxFileBytes + 1).write(to: big)
        let image = directory.appending(path: "Photo.png")
        try Data([0x89, 0x50]).write(to: image)
        #expect(NotesImport.text(of: text) == "Plan\nStep one")
        #expect(NotesImport.text(of: empty) == nil)
        #expect(NotesImport.text(of: big) == nil)
        #expect(NotesImport.text(of: image) == nil)
        #expect(NotesImport.isTextFile(directory.appending(path: "readme.md")))
        #expect(!NotesImport.isTextFile(directory.appending(path: "main.swift")))
        #expect(!NotesImport.isTextFile(directory.appending(path: "report.csv")))
        #expect(!NotesImport.isTextFile(directory.appending(path: "server.log")))
    }

    @Test func textFilesInOtherEncodingsReadCorrectlyOrNotAtAll() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let latin1 = directory.appending(path: "Latin.txt")
        try "café crème brûlée".data(using: .isoLatin1)!.write(to: latin1)
        let utf16 = directory.appending(path: "Wide.txt")
        try "Wide note".data(using: .utf16)!.write(to: utf16)
        let binary = directory.appending(path: "Binary.txt")
        try Data("Binary\0embedded\0NUL".utf8).write(to: binary)
        #expect(NotesImport.text(of: latin1) == "café crème brûlée")
        #expect(NotesImport.text(of: utf16) == "Wide note")
        #expect(NotesImport.text(of: binary) == nil)
    }

    @Test func settingsAreRemembered() {
        let defaults = UserDefaults(suiteName: "NotesTests-\(UUID().uuidString)")!
        let settings = NotesSettings(defaults: defaults)
        #expect(settings.isEnabled && settings.shelfText == .textFiles && settings.sort == .recentlyEdited)
        #expect(settings.showsTextCounts)
        settings.shelfText = .allText
        settings.sort = .oldestFirst
        settings.opensNewNote = true
        settings.showsTextCounts = false
        let again = NotesSettings(defaults: defaults)
        #expect(again.shelfText == .allText && again.sort == .oldestFirst && again.opensNewNote)
        #expect(!again.showsTextCounts)
    }
}
