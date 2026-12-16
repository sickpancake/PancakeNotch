import Foundation
import ModuleNotes
import ModuleShelf

/// A note sent to the Shelf (issue #146): a copy of its text as a Markdown file the Shelf owns, so it
/// drags out, AirDrops, pins and converts like any other file. The way back is `ShelfNotes`.
@MainActor
enum NotesShelf {
    static func send(fileName: String, text: String, to store: ShelfStore) -> NotesShelfResult {
        guard !store.isFull else { return .full }
        let folder: URL
        do {
            folder = try store.newFilesFolder()
        } catch {
            return .failed
        }
        let url = folder.appending(path: fileName)
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return .failed
        }
        let input = ShelfInput.file(url, owned: true)
        // Each send is a new file of its own, so it's never a duplicate: a second send is a second item.
        let path = url.resolvingSymlinksInPath().path
        guard case .done(let added) = store.add([input], duplicates: .addAgain), added > 0,
              let id = store.items.first(where: { $0.path == path })?.id else {
            store.discard([input])
            return .failed
        }
        return .added(undo: { [weak store] in _ = store?.remove([id]) })
    }
}
