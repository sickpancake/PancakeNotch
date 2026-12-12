import Foundation
import Testing
@testable import ModuleNotes
@testable import NotesCore

/// What the fake Shelf was asked to do.
@MainActor
private final class FakeShelf {
    var sends: [(name: String, text: String)] = []
    var undos = 0
    var result: @MainActor () -> NotesShelfResult = { .failed }

    func send(_ name: String, _ text: String) -> NotesShelfResult {
        sends.append((name, text))
        return result()
    }
}

/// Issue #146: Send to Shelf puts a copy of a note on the Shelf as "<first line>.md".
@MainActor
struct NotesSendToShelfTests {
    private func makeModule(_ texts: [String]) -> (NotesModule, [Note.ID]) {
        let suite = "NotesSendToShelfTests-\(UUID().uuidString)"
        let store = NotesStore(directory: nil)
        let ids = texts.compactMap { store.add($0, source: .dropped)?.id }
        let module = NotesModule(store: store, settings: NotesSettings(defaults: UserDefaults(suiteName: suite) ?? .standard))
        module.usesGlobalFind = false
        return (module, ids)
    }

    // MARK: File names

    @Test(arguments: [
        ("Meeting notes\nShip on Friday", "Meeting notes.md"),
        ("\n\n  Shopping list  \nEggs", "Shopping list.md"),
        ("Q3/Q4 plan: draft", "Q3 Q4 plan draft.md"),
        ("Tabs\tand\u{7}bells", "Tabs and bells.md"),
        (".hidden idea", "hidden idea.md"),
        ("Ends with dots...", "Ends with dots.md"),
        ("/:/", "Untitled.md"),
        ("   ", "Untitled.md"),
    ])
    func fileNameComesFromTheFirstLine(text: String, expected: String) {
        #expect(NotesExport.fileName(for: Note(text: text, created: .now)) == expected)
    }

    @Test func longTitlesAreCut() {
        let title = String(repeating: "a", count: 50) + " " + String(repeating: "b", count: 50)
        let name = NotesExport.fileName(for: Note(text: title, created: .now))
        #expect(name.hasSuffix(".md"))
        #expect(name.dropLast(3).count <= NotesExport.maxNameLength)
        #expect(name.hasPrefix(String(repeating: "a", count: 50)))
        #expect(!name.dropLast(3).hasSuffix(" "))
    }

    @Test func emojiTitlesAreCutWholeCharacters() {
        let title = String(repeating: "🥞", count: 80)
        let name = NotesExport.fileName(for: Note(text: title, created: .now))
        #expect(name == String(repeating: "🥞", count: NotesExport.maxNameLength) + ".md")
    }

    // MARK: Sending

    /// A Shelf that adds everything, counting each Undo.
    private func addingShelf(_ module: NotesModule) -> FakeShelf {
        let shelf = FakeShelf()
        shelf.result = { [unowned shelf] in .added(undo: { shelf.undos += 1 }) }
        module.sendsToShelf = shelf.send
        return shelf
    }

    @Test func sendsTheNoteTextUnderItsTitle() {
        let (module, ids) = makeModule(["Shopping list\nEggs\nFlour"])
        let shelf = addingShelf(module)
        module.sendToShelf(ids[0])
        #expect(shelf.sends.count == 1)
        #expect(shelf.sends.first?.name == "Shopping list.md")
        #expect(shelf.sends.first?.text == "Shopping list\nEggs\nFlour")
        #expect(module.shelfSent?.outcome == .added)
        #expect(module.shelfSent?.fileName == "Shopping list.md")
        #expect(module.shelfSent.map(NotesText.shelfSent) == "Shelf · Shopping list.md added")
        // Sending is a copy: the note stays as it was.
        #expect(module.store.notes.map(\.text) == ["Shopping list\nEggs\nFlour"])
    }

    @Test func sendingTwiceSendsTwice() {
        let (module, ids) = makeModule(["Plan"])
        let shelf = addingShelf(module)
        module.sendToShelf(ids[0])
        let first = module.shelfSent?.id
        module.sendToShelf(ids[0])
        #expect(shelf.sends.count == 2)
        #expect(module.shelfSent?.id != first)
    }

    @Test func undoTakesTheFileBackOnce() {
        let (module, ids) = makeModule(["Plan"])
        let shelf = addingShelf(module)
        module.sendToShelf(ids[0])
        module.undoSendToShelf()
        module.undoSendToShelf()
        #expect(shelf.undos == 1)
        #expect(module.shelfSent == nil)
        #expect(module.store.notes.count == 1)
    }

    @Test func emptyNoteSendsNothing() {
        let (module, _) = makeModule([])
        let note = module.store.add()
        let shelf = addingShelf(module)
        if let id = note?.id { module.sendToShelf(id) }
        #expect(shelf.sends.isEmpty)
        #expect(module.shelfSent == nil)
    }

    @Test func fullShelfSaysSoWithoutUndo() {
        let (module, ids) = makeModule(["Plan"])
        let shelf = FakeShelf()
        shelf.result = { .full }
        module.sendsToShelf = shelf.send
        module.sendToShelf(ids[0])
        #expect(module.shelfSent?.outcome == .full)
        #expect(module.shelfSent.map(NotesText.shelfSent) == "Shelf is full, note not sent")
        module.undoSendToShelf()
        #expect(module.shelfSent?.outcome == .full)
    }

    @Test func hiddenWhileTheShelfIsOff() {
        let (module, ids) = makeModule(["Plan"])
        #expect(!module.canSendToShelf)
        module.sendToShelf(ids[0])
        #expect(module.shelfSent == nil)
        _ = addingShelf(module)
        #expect(module.canSendToShelf)
        module.isSnapshot = true
        #expect(!module.canSendToShelf)
    }

    @Test func switchingAwayKeepsUndoUntilTheNotchCloses() {
        let (module, ids) = makeModule(["Plan"])
        let shelf = addingShelf(module)
        module.sendToShelf(ids[0])
        // A module switch hides the page but does not close the notch.
        module.notchDidClose()
        #expect(module.shelfSent?.outcome == .added)
        module.undoSendToShelf()
        #expect(shelf.undos == 1)

        module.sendToShelf(ids[0])
        module.notchWasClosed()
        #expect(module.shelfSent == nil)
        module.undoSendToShelf()
        #expect(shelf.undos == 1)
    }
}
