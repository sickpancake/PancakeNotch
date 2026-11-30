import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ModuleShelf
@testable import NotchCore

/// The Shelf header's buttons fit beside the tab next to the camera, so Clear all never reads "Cl…".
@MainActor
struct ShelfHeaderTests {
    @Test func theShortestClearAllFitsBesideTheTab() throws {
        let fixture = try ShelfFixture()
        let settings = ShelfSettings(defaults: UserDefaults(suiteName: "ShelfHeaderTests-\(UUID().uuidString)")!)
        let module = ShelfModule(store: fixture.makeStore(), settings: settings)
        module.offer([.text("a"), .text("b"), .text("c")])
        let layout = ShelfLayout(NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982))))
        let room = layout.headerSideWidth - NotchModuleBar.visitingTabRoom(title: module.title)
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
}
