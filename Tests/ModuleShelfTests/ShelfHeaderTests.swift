import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ModuleShelf
@testable import NotchCore

/// The Shelf header's buttons fit beside the tab next to the camera, so Clear all never reads "Cl…".
@MainActor
struct ShelfHeaderTests {
    func makeModule(_ fixture: ShelfFixture) -> ShelfModule {
        let settings = ShelfSettings(defaults: UserDefaults(suiteName: "ShelfHeaderTests-\(UUID().uuidString)")!)
        return ShelfModule(store: fixture.makeStore(), settings: settings)
    }

    /// The header's right side beside a visiting Shelf tab.
    func room(_ module: ShelfModule) -> CGFloat {
        let layout = ShelfLayout(NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982))))
        return layout.headerSideWidth - NotchModuleBar.visitingTabRoom(title: module.title)
    }

    @Test func theShortestClearAllFitsBesideTheTab() throws {
        let fixture = try ShelfFixture()
        let module = makeModule(fixture)
        module.offer([.text("a"), .text("b"), .text("c")])
        let room = room(module)
        func width(iconOnly: Bool) -> CGFloat {
            NSHostingView(rootView: ShelfItemsActions(module: module, clearAll: "Clear", iconOnly: iconOnly)).fittingSize.width
        }
        #expect(width(iconOnly: true) <= room)
        module.clearAll()
        #expect(module.confirmingClear)
        #expect(width(iconOnly: true) <= room)
        // The confirmation's words don't fit there, which is why the icon stands in for them.
        #expect(width(iconOnly: false) > room)
    }

    @Test func theTrashCanSaysClearAllInFull() throws {
        let fixture = try ShelfFixture()
        let module = makeModule(fixture)
        module.offer([.text("a"), .text("b")])
        let trash = ShelfClearAllButton(module: module, clearable: 2, clearAll: "Clear", iconOnly: true)
        #expect(trash.title == "Clear all")
        #expect(trash.tooltip == "Clear all")
        #expect(ShelfClearAllButton(module: module, clearable: 2, clearAll: "Clear", iconOnly: false).title == "Clear")
        module.clearAll()
        #expect(trash.tooltip == "Clear 2 items?")
    }

    @Test func undoStaysReadableBesideTheTab() throws {
        let fixture = try ShelfFixture()
        let module = makeModule(fixture)
        let note = ShelfPinNote(pinned: true, count: 1, previousPins: [:], previousOrder: [])
        let undo = NSHostingView(rootView: ShelfPillButton(title: "Undo") {}).fittingSize.width
        // Squeezed, the note gives way and Undo keeps its full width, which fits beside the tab.
        let squeezed = NSHostingController(rootView: ShelfPinNoteView(module: module, note: note))
            .sizeThatFits(in: CGSize(width: 1, height: 22)).width
        #expect(squeezed >= undo)
        #expect(undo <= room(module))
    }

    @Test func theArrowsLeaveAnEmptyShelfToTheNotch() throws {
        let fixture = try ShelfFixture()
        let module = makeModule(fixture)
        #expect(!module.handleKey(try ShelfDetailTests.key("\u{F703}", code: 124)))
        #expect(!module.handleKey(try ShelfDetailTests.key("\u{F702}", code: 123)))
        module.offer([.text("a")])
        #expect(module.handleKey(try ShelfDetailTests.key("\u{F703}", code: 124)))
    }
}
