import AppKit
import Foundation
import NotchCore
import Testing
@testable import ModuleShelf

/// Key presses for the keyboard tests (the Shelf's panel hands them to `handleKey`).
enum ShelfKey {
    static let left: UInt16 = 123, right: UInt16 = 124, space: UInt16 = 49, `return`: UInt16 = 36
    static let tab: UInt16 = 48, delete: UInt16 = 51, escape: UInt16 = 53

    static func event(_ code: UInt16, shift: Bool = false, isRepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: shift ? [.shift] : [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: isRepeat, keyCode: code
        ))
    }

    static func openEvent(modifiers: NSEvent.ModifierFlags = .command, isRepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: "o", charactersIgnoringModifiers: "o", isARepeat: isRepeat, keyCode: 31
        ))
    }

    static func copyEvent(modifiers: NSEvent.ModifierFlags = .command, isRepeat: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: modifiers.contains(.option) ? "ç" : "c", charactersIgnoringModifiers: "c",
            isARepeat: isRepeat, keyCode: 8
        ))
    }

    static func copyPathsEvent(modifiers: NSEvent.ModifierFlags = [.command, .option], isRepeat: Bool = false) throws -> NSEvent {
        try copyEvent(modifiers: modifiers, isRepeat: isRepeat)
    }
}

@MainActor
struct ShelfModuleTests {
    func makeModule(_ fixture: ShelfFixture, policy: ShelfSettings.DuplicatePolicy = .ask) -> (ShelfModule, NotchViewModel) {
        let defaults = UserDefaults(suiteName: "ShelfModuleTests-\(UUID().uuidString)")!
        let settings = ShelfSettings(defaults: defaults)
        settings.duplicatePolicy = policy
        let module = ShelfModule(store: fixture.makeStore(), settings: settings)
        let notch = NotchViewModel(
            layout: NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982))),
            pointerLocation: { CGPoint(x: 756, y: 300) }
        )
        notch.module = module
        return (module, notch)
    }

    /// Drags the Shelf takes stop below the menu bar unless the user lets Mission Control have the top.
    @Test func keepsDragsBelowTheMenuBarByDefault() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        #expect(module.settings.dragToTop == .openShelf)
        #expect(module.keepsDragsBelowMenuBar)
        module.settings.dragToTop = .allowMissionControl
        #expect(!module.keepsDragsBelowMenuBar)
    }

    @Test func dragToTopIsRemembered() {
        let defaults = UserDefaults(suiteName: "ShelfModuleTests-\(UUID().uuidString)")!
        ShelfSettings(defaults: defaults).dragToTop = .allowMissionControl
        #expect(ShelfSettings(defaults: defaults).dragToTop == .allowMissionControl)
    }

    /// From 15 items the notch rests with the Shelf in its ear, unless that's switched off.
    @Test func restsInCompactFromFifteenItems() async throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        module.offer(try fixture.files(14))
        #expect(notch.restingState == .closed)
        #expect(module.accessibilityStatus == nil)
        module.offer([.text("One more")])
        #expect(notch.restingState == .compact)
        #expect(module.accessibilityStatus == "Shelf, 15 items")

        // The setting is observed: the change arrives on a later main-actor turn.
        module.settings.showsInEars = false
        for _ in 0..<100 where notch.restingState != .closed { try await Task.sleep(for: .milliseconds(20)) }
        #expect(notch.restingState == .closed)
        module.settings.showsInEars = true
        for _ in 0..<100 where notch.restingState != .compact { try await Task.sleep(for: .milliseconds(20)) }
        #expect(notch.restingState == .compact)
    }

    /// A click on empty space clears the selection first; with nothing selected it shrinks the notch.
    @Test func emptySpaceClickDeselectsThenShrinks() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        module.offer(try fixture.files(2))
        notch.open()
        module.selection = [module.store.items[0].id]
        module.backgroundClicked()
        #expect(module.selection.isEmpty)
        #expect(notch.state == .expanded)
        module.backgroundClicked()
        #expect(notch.state == .compact)
    }

    @Test func earLabels() {
        #expect(ShelfModule.earLabel(count: 0) == "Shelf is empty")
        #expect(ShelfModule.earLabel(count: 16) == "Shelf, 16 items")
        #expect(ShelfModule.earLabel(count: 20) == "Shelf is full, 20 items")
    }

    /// A drag that opened the notch early shows the drop zones (with AirDrop, also for text) before
    /// AppKit reports it over the window.
    @Test func approachingDragShowsDropZonesWithAirDrop() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        notch.open()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("ShelfModuleTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("Pick up the cake", forType: .string)

        let airDrop = ShelfLayout(notch.layout).airDropZone
        module.dragApproaching(pasteboard, at: CGPoint(x: airDrop.midX, y: airDrop.midY))
        #expect(module.dragCanAirDrop)
        #expect(module.dropZone == .airDrop)
        module.dragApproaching(pasteboard, at: CGPoint(x: airDrop.minX - 100, y: airDrop.midY))
        #expect(module.dropZone == .shelf)
        module.dragEnded()
        #expect(module.dropZone == nil)
    }

    @Test func fullShelfHoldsTheRestAndAddsThemOnceThereIsRoom() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        let inputs = try fixture.files(22)
        module.offer(inputs)
        #expect(module.prompt == .full(pending: Array(inputs.suffix(2))))
        #expect(notch.restingState == .compact)
        #expect(module.holdsOpen)

        module.startChoosing()
        module.selection = Set(module.store.items.prefix(3).map(\.id))
        module.removeChosen()

        #expect(module.prompt == nil)
        #expect(module.store.items.count == 19)
        #expect(module.store.items.filter { $0.displayName == "f20.txt" }.count == 1)
        // Still nearly full (19): the tray stays in the ear.
        #expect(notch.restingState == .compact)
        #expect(!module.holdsOpen)
    }

    @Test func clearingForPendingAddsEverythingWaiting() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer(try fixture.files(25))
        // The first click only asks; nothing is removed yet.
        module.clearForPending()
        #expect(module.confirmingClear)
        #expect(module.store.items.count == 20)
        #expect(module.prompt != nil)
        module.clearForPending()
        #expect(!module.confirmingClear)
        #expect(module.prompt == nil)
        #expect(module.store.items.count == 5)
    }

    @Test func duplicatePromptAndRememberedAnswer() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a"), .text("b")])
        module.offer([.text("a"), .text("c")])
        #expect(module.prompt == .duplicates(inputs: [.text("a"), .text("c")], count: 1))

        module.answerDuplicates(.moveToFront, remember: true)
        #expect(module.prompt == nil)
        #expect(module.store.items.map(\.displayName) == ["c", "a", "b"])
        #expect(module.settings.duplicatePolicy == .moveToFront)
    }

    @Test func dismissingDuplicatesAddsOnlyTheNewOnes() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a")])
        module.offer([.text("a"), .text("new")])
        module.dismissPrompt()
        #expect(module.store.items.map(\.displayName) == ["new", "a"])
    }

    @Test func closingTheNotchDiscardsHeldItems() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        notch.open()
        module.offer(try fixture.files(21))
        notch.close()
        #expect(module.prompt == nil)
        #expect(module.store.items.count == 20)
    }

    @Test func shiftClickSelectsARange() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a"), .text("b"), .text("c"), .text("d")])
        let ids = module.store.items.map(\.id)
        module.click(ids[0], modifiers: [])
        module.click(ids[2], modifiers: .shift)
        #expect(module.selection == Set(ids[0...2]))
        module.click(ids[3], modifiers: .command)
        #expect(module.selection.count == 4)
        #expect(module.targets(for: ids[1]).count == 4)
    }

    @Test func commandOOpensFilesFromAnArrowKeySelection() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        let first = try fixture.file("first.txt")
        let second = try fixture.file("second.txt")
        module.offer([
            .file(first, owned: false), .text("a note"), .link(URL(string: "https://example.com")!),
            .file(second, owned: false),
        ])
        var opened: [String] = []
        module.openDefaultURL = { opened.append($0.resolvingSymlinksInPath().path) }
        notch.open(focusing: module.moduleID)
        let open = try ShelfKey.openEvent()

        #expect(!notch.handleKey(open))
        #expect(notch.handleKey(try ShelfKey.event(ShelfKey.right)))
        #expect(notch.handleKey(open))
        #expect(opened == [first.resolvingSymlinksInPath().path])
        opened.removeAll()

        for _ in 0..<3 {
            #expect(notch.handleKey(try ShelfKey.event(ShelfKey.right, shift: true)))
        }
        #expect(module.selection.count == 4)
        #expect(notch.handleKey(open))
        #expect(notch.handleKey(try ShelfKey.openEvent(isRepeat: true)))
        #expect(opened == [first, second].map { $0.resolvingSymlinksInPath().path })
        #expect(module.copiedID == nil)
    }

    @Test func commandOLeavesTextAndLinkSelectionsAndEditorsUnhandled() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a note"), .link(URL(string: "https://example.com")!)])
        module.openDefaultURL = { _ in Issue.record("A non-file item opened") }
        let open = try ShelfKey.openEvent()

        for item in module.store.items {
            module.click(item.id, modifiers: [])
            #expect(!module.handleKey(open))
            module.openDetail(item.id)
            #expect(module.detailID == item.id)
            #expect(!module.handleKey(open))
            module.closeDetail()
        }
    }

    @Test func commandOLeavesPromptsAndOtherModifiersUnhandled() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        let inputs = try fixture.files(ShelfStore.capacity + 1)
        module.offer(inputs)
        let id = try #require(module.store.items.first?.id)
        let open = try ShelfKey.openEvent()
        module.openDefaultURL = { _ in Issue.record("A file opened") }

        module.click(id, modifiers: [])
        #expect(module.selection == [id])
        #expect(!module.handleKey(open))
        module.startChoosing()
        module.click(id, modifiers: [])
        #expect(module.isChoosing)
        #expect(module.selection == [id])
        #expect(!module.handleKey(open))
        module.dismissPrompt()

        module.click(id, modifiers: [])
        module.clearAll()
        #expect(module.confirmingClear)
        #expect(!module.handleKey(open))
        module.click(id, modifiers: [])

        let otherModifiers: [NSEvent.ModifierFlags] = [[], [.command, .shift], [.command, .option], [.command, .control]]
        for modifiers in otherModifiers {
            #expect(!module.handleKey(try ShelfKey.openEvent(modifiers: modifiers)))
        }
    }

    @Test func optionCommandCCopiesSelectedFilePathsAndKeepsCommandCUnchanged() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("ShelfModuleTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        module.pasteboardForCopy = { pasteboard }

        let first = try fixture.file("first.txt")
        let second = try fixture.file("second.txt")
        module.offer([
            .file(first, owned: false), .text("a note"), .link(URL(string: "https://example.com")!),
            .file(second, owned: false),
        ])
        let firstItem = try #require(module.store.items.first)
        let secondItem = try #require(module.store.items.last)
        let firstPath = try #require(module.store.resolvedURL(for: firstItem)?.path)
        let secondPath = try #require(module.store.resolvedURL(for: secondItem)?.path)
        notch.open(focusing: module.moduleID)

        let copyPaths = try ShelfKey.copyPathsEvent()
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        #expect(!notch.handleKey(copyPaths))
        #expect(pasteboard.string(forType: .string) == "before")

        // One selected file: copies its resolved path and flashes Copied on the tile.
        #expect(notch.handleKey(try ShelfKey.event(ShelfKey.right)))
        #expect(notch.handleKey(copyPaths))
        #expect(pasteboard.string(forType: .string) == firstPath)
        #expect(module.copiedID == firstItem.id)

        // Key repeat is consumed without rewriting the clipboard.
        pasteboard.clearContents()
        pasteboard.setString("sentinel", forType: .string)
        #expect(notch.handleKey(try ShelfKey.copyPathsEvent(isRepeat: true)))
        #expect(pasteboard.string(forType: .string) == "sentinel")

        // Mixed multi-selection: copies only the selected files' resolved paths, one per line.
        for _ in 0..<3 {
            #expect(notch.handleKey(try ShelfKey.event(ShelfKey.right, shift: true)))
        }
        #expect(module.selection.count == 4)
        #expect(notch.handleKey(copyPaths))
        #expect(pasteboard.string(forType: .string) == [firstPath, secondPath].joined(separator: "\n"))

        // ⌘C still copies the Shelf items themselves (file URLs, text, links).
        #expect(notch.handleKey(try ShelfKey.copyEvent()))
        let copiedURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        #expect(copiedURLs?.map { $0.resolvingSymlinksInPath().path } == [first, second].map { $0.resolvingSymlinksInPath().path })
    }

    @Test func optionCommandCWorksInFilePreviewAndLeavesOtherStatesUnhandled() throws {
        let fixture = try ShelfFixture()
        let defaults = UserDefaults(suiteName: "ShelfModuleTests-\(UUID().uuidString)")!
        let settings = ShelfSettings(defaults: defaults)
        let clipboardFolder = FileManager.default.temporaryDirectory.appending(path: "ShelfClipboard-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: clipboardFolder) }
        let clipboardBoard = NSPasteboard(name: NSPasteboard.Name("ShelfClipboard-\(UUID().uuidString)"))
        defer { clipboardBoard.releaseGlobally() }
        let clipboard = ShelfClipboard(directory: clipboardFolder, pasteboard: clipboardBoard)
        let module = ShelfModule(store: fixture.makeStore(), settings: settings, clipboard: clipboard)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("ShelfCopyPaths-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        module.pasteboardForCopy = { pasteboard }

        let file = try fixture.file("preview.txt")
        module.offer([
            .file(file, owned: false), .text("a note"), .link(URL(string: "https://example.com")!),
        ])
        let items = module.store.items
        let copyPaths = try ShelfKey.copyPathsEvent()

        // File preview copies its path.
        let expectedPath = try #require(module.store.resolvedURL(for: items[0])?.path)
        module.openDetail(items[0].id)
        #expect(module.handleKey(copyPaths))
        #expect(pasteboard.string(forType: .string) == expectedPath)
        module.closeDetail()

        // Text and link tiles and editors leave ⌥⌘C unhandled.
        pasteboard.clearContents()
        pasteboard.setString("untouched", forType: .string)
        for item in items.dropFirst() {
            module.click(item.id, modifiers: [])
            #expect(!module.handleKey(copyPaths))
            module.openDetail(item.id)
            #expect(!module.handleKey(copyPaths))
            module.closeDetail()
        }

        // Clipboard row leaves ⌥⌘C unhandled.
        _ = clipboard.record(.text("recent"))
        module.showClipboard(true)
        #expect(module.showsClipboard)
        #expect(!module.handleKey(copyPaths))
        module.showClipboard(false)

        // Confirming clear and wrong modifier combinations leave ⌥⌘C unhandled.
        module.click(items[0].id, modifiers: [])
        module.clearAll()
        #expect(module.confirmingClear)
        #expect(!module.handleKey(copyPaths))
        module.click(items[0].id, modifiers: [])

        let otherModifiers: [NSEvent.ModifierFlags] = [[], [.option], [.command, .shift], [.command, .option, .shift], [.command, .control]]
        for modifiers in otherModifiers {
            #expect(!module.handleKey(try ShelfKey.copyPathsEvent(modifiers: modifiers)))
        }

        // Unresolvable file leaves ⌥⌘C unhandled.
        try FileManager.default.removeItem(at: file)
        #expect(!module.handleKey(copyPaths))
        #expect(pasteboard.string(forType: .string) == "untouched")

        // Prompts (.full and .choosing) leave ⌥⌘C unhandled.
        module.offer(try fixture.files(ShelfStore.capacity + 1))
        let firstID = try #require(module.store.items.first?.id)
        module.click(firstID, modifiers: [])
        #expect(!module.handleKey(copyPaths))
        module.startChoosing()
        module.click(firstID, modifiers: [])
        #expect(!module.handleKey(copyPaths))
        #expect(pasteboard.string(forType: .string) == "untouched")
    }

    @Test func clearAllNeedsASecondClick() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a")])
        module.clearAll()
        #expect(module.store.items.count == 1)
        #expect(module.confirmingClear)
        module.clearAll()
        #expect(module.store.items.isEmpty)
    }

    @Test func dragOutRemovesOnlyWhenAskedTo() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a")])
        let id = try #require(module.store.items.first?.id)
        module.setDraggingOut(true)
        module.dragOutEnded([id], operation: .copy)
        #expect(module.store.items.count == 1)
        #expect(!module.holdsOpen)

        module.settings.removeAfterDragOut = true
        module.dragOutEnded([id], operation: .copy)
        #expect(module.store.items.isEmpty)
    }

    @Test func dragOutIsCopyUnlessMoveIsChosen() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        #expect(module.dragOperations(outside: true) == .copy)
        #expect(module.dragOperations(outside: false) == [])
        module.settings.dragOutMode = .move
        #expect(module.dragOperations(outside: true).contains(.move))
    }
}

@MainActor
struct ShelfModuleReviewTests {
    func makeModule(_ fixture: ShelfFixture) -> (ShelfModule, NotchViewModel) {
        let settings = ShelfSettings(defaults: UserDefaults(suiteName: "ShelfModuleReviewTests-\(UUID().uuidString)")!)
        let module = ShelfModule(store: fixture.makeStore(), settings: settings)
        let notch = NotchViewModel(layout: NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982))))
        notch.module = module
        return (module, notch)
    }

    @Test func duplicatesDroppedWhileFullAreNotQueued() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        let inputs = try fixture.files(21)
        module.offer(inputs)
        module.offer([inputs[0], inputs[20]])
        #expect(module.prompt == .full(pending: [inputs[20]]))
    }

    @Test func switchingTheShelfOffDiscardsWaitingItems() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        module.offer(try fixture.files(21))
        notch.module = nil
        #expect(module.prompt == nil)
        #expect(notch.restingState == .closed)
    }

    @Test func shiftArrowGrowsAndShrinksFromTheAnchor() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer([.text("a"), .text("b"), .text("c")])
        let ids = module.store.items.map(\.id)
        module.click(ids[0], modifiers: [])
        module.moveSelection(by: 1, extending: true)
        module.moveSelection(by: 1, extending: true)
        #expect(module.selection == Set(ids))
        module.moveSelection(by: -1, extending: true)
        #expect(module.selection == Set(ids[0...1]))
    }

    @Test func aCardRaisedWhileClosedOpensTheNotch() throws {
        let fixture = try ShelfFixture()
        let (module, notch) = makeModule(fixture)
        module.offer([.text("a")])
        module.offer([.text("a")])
        #expect(notch.state == .expanded)
    }

    // MARK: Keyboard cursor

    /// The arrow keys move a cursor the tile row scrolls to, so the selected tile never sits off screen.
    @Test func theCursorFollowsTheArrowKeys() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer(try fixture.files(12))
        let ids = module.store.items.map(\.id)

        func press(_ code: UInt16, shift: Bool = false) throws { #expect(module.handleKey(try ShelfKey.event(code, shift: shift))) }
        for _ in 0..<8 { try press(ShelfKey.right) }
        #expect(module.selectionCursor == ids[7])
        #expect(module.selection == [ids[7]])

        // ⇧ extends from where the selection started; the cursor is the far end.
        try press(ShelfKey.right, shift: true)
        try press(ShelfKey.right, shift: true)
        #expect(module.selection == Set(ids[7...9]))
        #expect(module.selectionCursor == ids[9])
        try press(ShelfKey.left, shift: true)
        #expect(module.selection == Set(ids[7...8]))
        #expect(module.selectionCursor == ids[8])

        // A click moves it too, and the end of the row stops it.
        module.click(ids[2], modifiers: [])
        #expect(module.selectionCursor == ids[2])
        for _ in 0..<20 { try press(ShelfKey.right) }
        #expect(module.selectionCursor == ids[11])

        // A removed tile can't be the cursor.
        module.remove([ids[11]])
        #expect(module.selectionCursor == nil)
    }

    /// Choosing what to remove from the keyboard: arrows move a ring, Space or Return ticks, Delete removes.
    @Test func choosingWorksFromTheKeyboard() throws {
        let fixture = try ShelfFixture()
        let (module, _) = makeModule(fixture)
        module.offer(try fixture.files(ShelfStore.capacity + 3))
        guard case .full(let waiting) = module.prompt else { Issue.record("expected the full card"); return }
        #expect(waiting.count == 3)
        let ids = module.store.items.map(\.id)

        module.startChoosing()
        #expect(module.isChoosing)
        #expect(module.selectionCursor == ids[0])

        func press(_ code: UInt16, isRepeat: Bool = false) throws {
            #expect(module.handleKey(try ShelfKey.event(code, isRepeat: isRepeat)))
        }
        try press(ShelfKey.right)
        try press(ShelfKey.right)
        #expect(module.selectionCursor == ids[2])
        #expect(module.selection.isEmpty) // moving the ring doesn't tick

        try press(ShelfKey.space)
        #expect(module.selection == [ids[2]])
        try press(ShelfKey.space, isRepeat: true) // a held key doesn't tick and untick
        #expect(module.selection == [ids[2]])
        try press(ShelfKey.right)
        try press(ShelfKey.return)
        #expect(module.selection == [ids[2], ids[3]]) // ticking adds: several can be chosen
        try press(ShelfKey.left)
        try press(ShelfKey.space)
        #expect(module.selection == [ids[3]])

        // The mouse still works and moves the ring with it.
        module.click(ids[9], modifiers: [])
        #expect(module.selection == [ids[3], ids[9]])
        #expect(module.selectionCursor == ids[9])
        #expect(module.isChoosing)

        // Delete removes what's ticked; the waiting items take the room, and what still waits stays a choice.
        try press(ShelfKey.delete)
        #expect(!module.store.items.contains { ids[3] == $0.id || ids[9] == $0.id })
        #expect(module.store.items.count == ShelfStore.capacity)
        guard case .choosing(let rest) = module.prompt else { Issue.record("expected to keep choosing"); return }
        #expect(rest.count == 1)
        // Delete with nothing ticked removes nothing.
        module.selection = []
        let count = module.store.items.count
        try press(ShelfKey.delete)
        #expect(module.store.items.count == count)

        // Esc goes back to the full card, as before.
        try press(ShelfKey.escape)
        #expect(module.prompt == .full(pending: rest))
    }

}
