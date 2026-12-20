import AppKit
import ConvertKit
import NotchCore
import os
import UniformTypeIdentifiers

/// Demo Shelf states for the off-screen snapshot (`PANCAKENOTCH_SNAPSHOT`). Everything lives in a
/// temporary folder; the user's real Shelf is never touched.
@MainActor
public enum ShelfSnapshot {
    /// A Shelf with `count` empty example files in a temporary folder (removed when the store is),
    /// e.g. a nearly full one next to Now Playing.
    public static func module(itemCount count: Int, clipboard: ShelfClipboard? = nil) -> ShelfModule {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PancakeNotch-shelf-snapshot-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder.appending(path: "Docs"), withIntermediateDirectories: true)
        let store = ShelfStore(directory: folder.appending(path: "Shelf"))
        let inputs = (0..<count).map { index -> ShelfInput in
            let url = folder.appending(path: "Docs/File \(index + 1).pdf")
            FileManager.default.createFile(atPath: url.path, contents: Data())
            return .file(url, owned: false)
        }
        store.add(inputs, duplicates: .addAgain)
        let settings = ShelfSettings(defaults: UserDefaults(suiteName: "io.github.sickpancake.PancakeNotch.snapshots.shelf") ?? .standard)
        let module = ShelfModule(store: store, settings: settings, clipboard: clipboard)
        module.isSnapshot = true
        return module
    }

    public static func models(layout: NotchLayout) -> [NotchViewModel] {
        let root = FileManager.default.temporaryDirectory.appending(path: "PancakeNotch-shelf-snapshot-\(UUID().uuidString)")
        var rows: [NotchViewModel] = []

        func row(_ state: NotchState = .expanded, files: [String] = [], extra: [ShelfInput] = [], clipboard: ShelfClipboard? = nil, setUp: (ShelfModule) -> Void = { _ in }) {
            let folder = root.appending(path: "\(rows.count)")
            try? FileManager.default.createDirectory(at: folder.appending(path: "Docs"), withIntermediateDirectories: true)
            let store = ShelfStore(directory: folder.appending(path: "Shelf"))
            let inputs = files.map { name -> ShelfInput in
                let url = folder.appending(path: "Docs/\(name)")
                FileManager.default.createFile(atPath: url.path, contents: Data())
                return .file(url, owned: false)
            }
            store.add(inputs + extra, duplicates: .addAgain)
            let settings = ShelfSettings(defaults: UserDefaults(suiteName: "io.github.sickpancake.PancakeNotch.snapshots.shelf") ?? .standard)
            let module = ShelfModule(store: store, settings: settings, clipboard: clipboard)
            module.isSnapshot = true
            module.thumbnails.preload(Dictionary(uniqueKeysWithValues: store.items.compactMap { item in
                item.fileURL.map { (item.id, NSWorkspace.shared.icon(for: UTType(filenameExtension: $0.pathExtension) ?? .data)) }
            }))
            let model = NotchViewModel(layout: layout, state: state)
            model.module = module
            setUp(module)
            rows.append(model)
        }

        let files = ["Quarterly Report.pdf", "Holiday.jpg", "Archive.zip", "Slides.key", "Notes.md", "Song.mp3", "Budget.numbers"]
        let extras: [ShelfInput] = [.text("Pick up the cake at 5, and don't forget the candles"), .link(URL(string: "https://github.com/sickpancake")!)]

        row()
        row(files: Array(files.prefix(4)), extra: extras) { module in
            module.selection = Set(module.store.items.prefix(2).map(\.id))
        }
        row { module in
            module.dropZone = .airDrop
            module.dragCanAirDrop = true
        }
        row(files: ["Report.pdf"]) { module in
            module.prompt = .duplicates(inputs: [], count: 1)
        }
        let full = (1...20).map { "File \($0).pdf" }
        row(files: full) { module in
            module.prompt = .full(pending: [.text("a"), .text("b")])
        }
        row(files: full) { module in
            module.prompt = .choosing(pending: [.text("a")])
            module.selection = Set(module.store.items.prefix(3).map(\.id))
        }
        row(.compact, files: full)
        row(.compact, files: Array(full.prefix(16)))
        row(.compact, files: Array(full.prefix(3)))
        row(.compact)
        row(files: files, extra: extras) { module in
            module.confirmingClear = true
            module.copiedID = module.store.items.first(where: { !$0.isFile })?.id
        }

        // Pinning: two pinned items in front, then the note with Undo right after pinning, then a full
        // Shelf where every item is pinned (only choosing can make room).
        row(files: files, extra: extras) { module in
            let ids = module.store.items.filter { ["Song.mp3", "Holiday.jpg"].contains($0.displayName) }.map(\.id)
            module.store.setPinned(ids, true)
        }
        // Auto-clear countdown badges (#127): pinned items keep the pin mark; unpinned items show days,
        // hours or "soon" in the top-left corner.
        do {
            let folder = root.appending(path: "\(rows.count)")
            try? FileManager.default.createDirectory(at: folder.appending(path: "Docs"), withIntermediateDirectories: true)
            let now = Date()
            let clock = OSAllocatedUnfairLock(initialState: now)
            let store = ShelfStore(directory: folder.appending(path: "Shelf"), now: { clock.withLock { $0 } })
            let timed: [(String, TimeInterval)] = [
                ("Invoice.pdf", 0),
                ("Notes.md", 6 * 86_400 + 23.5 * 3_600), // soon (30 min left)
                ("Slides.key", 6.5 * 86_400),             // 12h left
                ("Quarterly Report.pdf", 5 * 86_400),     // 2d left
                ("Holiday.jpg", 1 * 86_400),              // 6d left
            ]
            for (name, age) in timed {
                let url = folder.appending(path: "Docs/\(name)")
                FileManager.default.createFile(atPath: url.path, contents: Data())
                clock.withLock { $0 = now.addingTimeInterval(-age) }
                store.add([.file(url, owned: false)], duplicates: .addAgain)
            }
            clock.withLock { $0 = now.addingTimeInterval(-3 * 86_400) }
            store.add([.text("Pick up the cake at 5")], duplicates: .addAgain)
            clock.withLock { $0 = now }
            if let pinnedID = store.items.first(where: { $0.displayName == "Invoice.pdf" })?.id {
                store.setPinned([pinnedID], true)
            }
            let defaults = UserDefaults(suiteName: "io.github.sickpancake.PancakeNotch.snapshots.shelf.expiry") ?? .standard
            let settings = ShelfSettings(defaults: defaults)
            settings.autoClear = .week
            let module = ShelfModule(store: store, settings: settings)
            module.isSnapshot = true
            module.thumbnails.preload(Dictionary(uniqueKeysWithValues: store.items.compactMap { item in
                item.fileURL.map { (item.id, NSWorkspace.shared.icon(for: UTType(filenameExtension: $0.pathExtension) ?? .data)) }
            }))
            let model = NotchViewModel(layout: layout, state: .expanded)
            model.module = module
            rows.append(model)
        }
        row(files: files, extra: extras) { module in
            module.store.setPinned(module.store.items.suffix(1).map(\.id), true)
            module.pinNote = ShelfPinNote(pinned: true, count: 1, previousPins: [:], previousOrder: [])
        }
        row(files: full) { module in
            module.store.setPinned(module.store.items.map(\.id), true)
            module.prompt = .full(pending: [.text("a")])
        }

        // The tall notch: text editor, link editor, file preview.
        let note = "Pick up the cake at 5, and don't forget the candles.\n\nAlso: call the bakery about the gluten-free one, and check if the shop on the corner still sells the sparkly number candles."
        for input: ShelfInput in [.text(note), .link(URL(string: "https://github.com/sickpancake/PancakeNotch")!)] {
            row(extra: [input]) { module in
                module.detailID = module.store.items.first?.id
            }
        }
        row(files: ["Quarterly Report.pdf"]) { module in
            module.detailID = module.store.items.first?.id
            module.largePreview.preload(NSWorkspace.shared.icon(for: .pdf))
        }
        // A pinned file in the tall notch: the filled pin beside the back arrow, and "kept until you unpin it".
        row(files: ["Contract.pdf"]) { module in
            module.store.setPinned(module.store.items.map(\.id), true)
            module.detailID = module.store.items.first?.id
            module.largePreview.preload(NSWorkspace.shared.icon(for: .pdf))
        }

        // Convert (ADR-0038): the drop zone (and dimmed for files with no other format), then the row of
        // formats in the medium panel, converting, done, failed, and the strip when it ends out of sight.
        for zone in [ShelfModule.ConvertZone.ready, .cantConvert] {
            row { module in
                module.dropZone = zone == .ready ? .convert : .shelf
                module.convertZone = zone
                module.dragCanAirDrop = true
            }
        }
        func convert(_ module: ShelfModule, _ names: [String], _ options: [ConvertOption], _ phase: ShelfConversion.Phase, progress: Double = 0) {
            let session = ShelfConversion(sources: names.map { root.appending(path: "Docs/\($0)") }, phase: phase)
            session.options = options
            session.focus = options.first(where: \.isAvailable)?.format
            session.progress = progress
            module.conversion = session
            module.notch?.setPanelHeight(.medium)
        }
        let photo: [ConvertOption] = [
            ConvertOption(format: .jpeg), ConvertOption(format: .png, note: .tooBig), ConvertOption(format: .tiff, note: .tooBig),
            ConvertOption(format: .pdf),
        ]
        row(files: files) { module in
            convert(module, ["Holiday.heic"], photo, .choosing)
        }
        row(files: files) { module in
            convert(module, ["Holiday.heic", "Receipt.jpg", "Ticket.pdf"], [ConvertOption(format: .combinedPDF)], .choosing)
        }
        row(files: files) { module in
            let clip: [ConvertOption] = [ConvertOption(format: .mp4), ConvertOption(format: .audioOnly), ConvertOption(format: .gif, note: .tooLong)]
            convert(module, ["Birthday.mov"], clip, .converting(.mp4), progress: 0.42)
        }
        row(files: ["Holiday.jpg"]) { module in
            let made = module.store.items.compactMap(\.fileURL)
            convert(module, ["Holiday.heic"], photo, .done(ShelfConversion.Done(format: .jpeg, files: made, failed: 0, keptInShelf: false)))
        }
        row { module in
            convert(module, ["Holiday.heic"], photo, .failed(ConvertFailure.failed.message))
        }
        row(.compact, files: Array(full.prefix(3))) { module in
            module.peekNote = ShelfPeekNote(text: ShelfModule.doneText(files: [URL(fileURLWithPath: "/Report.pdf")]), symbol: "checkmark.circle.fill")
            module.notch?.peekForSnapshot(module)
        }
        row(.compact, files: Array(full.prefix(3))) { module in
            module.peekNote = .screenshotAdded
            module.notch?.peekForSnapshot(module)
        }

        // The app window's preview: example items, open and shrunk.
        for state in [NotchState.expanded, .compact] {
            let model = NotchViewModel(layout: layout, state: state)
            model.module = ShelfPreviewModule()
            rows.append(model)
        }

        try? FileManager.default.removeItem(at: root)
        // The Clipboard row (#79): recent copies with one pinned, then empty while history is on.
        // With items on the Shelf the Clipboard pill shares the header with the drag handle and Clear all.
        row(files: Array(files.prefix(3)), clipboard: PracticeClipboard.make(directory: root.appending(path: "ClipboardPill")))
        row(files: Array(files.prefix(2)), clipboard: PracticeClipboard.make(directory: root.appending(path: "Clipboard"))) { module in
            module.showClipboard(true)
        }
        row(files: Array(files.prefix(2)), clipboard: PracticeClipboard.make(directory: root.appending(path: "ClipboardSearch"))) { module in
            module.showClipboard(true)
            module.isSearchingClipboard = true
            module.setClipboardQuery("pancake")
        }
        row(files: Array(files.prefix(2)), clipboard: PracticeClipboard.make(directory: root.appending(path: "ClipboardNoMatch"))) { module in
            module.showClipboard(true)
            module.isSearchingClipboard = true
            module.setClipboardQuery("zzzz")
        }
        row(clipboard: PracticeClipboard.make(directory: root.appending(path: "EmptyClipboard"), seeded: false, running: true)) { module in
            module.showClipboard(true)
        }
        return rows
    }
}
