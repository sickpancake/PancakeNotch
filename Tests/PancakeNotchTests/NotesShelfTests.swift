import Foundation
import ModuleNotes
import ModuleShelf
import Testing
@testable import PancakeNotch

/// Issue #146: a note sent to the Shelf is a Markdown file the Shelf owns, and Undo takes it back off.
@MainActor
@Suite struct NotesShelfTests {
    private func store() throws -> ShelfStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "NotesShelfTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return ShelfStore(directory: folder)
    }

    @Test func sendAddsOneOwnedMarkdownFile() throws {
        let store = try store()
        let result = NotesShelf.send(fileName: "Shopping list.md", text: "Shopping list\nEggs", to: store)
        guard case .added = result else {
            Issue.record("expected the note to be added, got \(result)")
            return
        }
        #expect(store.items.count == 1)
        let item = try #require(store.items.first)
        #expect(item.isOwnedFile)
        let url = try #require(item.fileURL)
        #expect(url.lastPathComponent == "Shopping list.md")
        #expect(try String(contentsOf: url, encoding: .utf8) == "Shopping list\nEggs")
    }

    @Test func sendingTwiceAddsTwoItems() throws {
        let store = try store()
        _ = NotesShelf.send(fileName: "Plan.md", text: "Plan", to: store)
        _ = NotesShelf.send(fileName: "Plan.md", text: "Plan", to: store)
        #expect(store.items.count == 2)
        #expect(Set(store.items.compactMap(\.path)).count == 2)
    }

    @Test func undoRemovesTheItemAndItsFile() throws {
        let store = try store()
        guard case .added(let undo) = NotesShelf.send(fileName: "Plan.md", text: "Plan", to: store) else {
            Issue.record("expected the note to be added")
            return
        }
        let url = try #require(store.items.first?.fileURL)
        undo()
        #expect(store.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func undoLeavesOtherItemsAlone() throws {
        let store = try store()
        guard case .added(let undo) = NotesShelf.send(fileName: "Plan.md", text: "Plan", to: store) else {
            Issue.record("expected the note to be added")
            return
        }
        store.add([.text("Kept")], duplicates: .addAgain)
        undo()
        #expect(store.items.count == 1)
        #expect(store.items.first?.kind == .text("Kept"))
    }

    @Test func fullShelfAddsNothing() throws {
        let store = try store()
        store.add((0..<ShelfStore.capacity).map { .text("Item \($0)") }, duplicates: .addAgain)
        #expect(store.isFull)
        guard case .full = NotesShelf.send(fileName: "Plan.md", text: "Plan", to: store) else {
            Issue.record("expected a full Shelf")
            return
        }
        #expect(store.items.count == ShelfStore.capacity)
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: store.filesDirectory.path)) ?? []
        #expect(folders.isEmpty)
    }
}
