import AppKit
import Testing
@testable import ModuleNotes
@testable import NotesCore

@MainActor
struct NotesDropTests {
    @Test func fileDragsUseTheExtensionAndReadOnDrop() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let module = NotesModule(store: NotesStore(directory: nil), settings: NotesSettings(defaults: .standard))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".MD")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(board.writeObjects([file as NSURL]))
        #expect(module.canAcceptDrag(board))
        #expect(NotesModule.texts(on: board, includingText: true).isEmpty)
        try "New contents".write(to: file, atomically: true, encoding: .utf8)
        #expect(NotesModule.texts(on: board, includingText: true).first?.text == "New contents")

        board.clearContents()
        board.setString(file.appendingPathExtension("csv").absoluteString, forType: .fileURL)
        board.setString("Fallback", forType: .string)
        #expect(!module.canAcceptDrag(board))
        #expect(NotesModule.texts(on: board, includingText: true).isEmpty)
    }

    @Test func textDragMatchesDrop() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let module = NotesModule(store: NotesStore(directory: nil), settings: NotesSettings(defaults: .standard))
        for text in ["A note", "  ", "https://example.org"] {
            board.clearContents()
            board.setString(text, forType: .string)
            #expect(module.canAcceptDrag(board) == (text == "A note"))
            #expect(NotesModule.texts(on: board, includingText: true).first?.text == (text == "A note" ? text : nil))
            #expect(NotesModule.texts(on: board, includingText: false).isEmpty)
        }
    }
}
