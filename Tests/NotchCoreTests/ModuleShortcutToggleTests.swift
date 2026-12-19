import AppKit
import SwiftUI
import Testing
@testable import NotchCore

@MainActor
struct ModuleShortcutToggleTests {
    private let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))

    private func makeModel() -> NotchViewModel {
        let model = NotchViewModel(
            layout: layout,
            behavior: NotchBehavior(openDelay: .milliseconds(10), closeDelay: .milliseconds(10)),
            pointerLocation: { CGPoint(x: 5, y: 5) },
            isMissionControlActive: { false }
        )
        model.modules = [WaitingModule("shelf"), WaitingModule("notes"), WaitingModule("timer")]
        return model
    }

    @Test func closedOpensOnModuleSwitchesBetweenModulesAndTogglesClosed() {
        let model = makeModel()
        #expect(model.state == .closed)

        // Closed -> opens expanded on Notes.
        model.toggle(moduleID: "notes")
        #expect(model.state == .expanded)
        #expect(model.showsModule)
        #expect(model.selectedModule?.moduleID == "notes")

        // Open on Notes -> pressing Shelf switches without closing.
        model.toggle(moduleID: "shelf")
        #expect(model.state == .expanded)
        #expect(model.showsModule)
        #expect(model.selectedModule?.moduleID == "shelf")

        // Already on Shelf -> pressing Shelf again closes the notch.
        model.toggle(moduleID: "shelf")
        #expect(model.state == .closed)
    }

    @Test func openOnHomeOrLibrarySwitchesToModuleWithoutClosing() {
        let model = makeModel()
        model.open(focusing: "shelf")
        model.toggleHome()
        #expect(model.showsHome)

        model.toggle(moduleID: "notes")
        #expect(model.state == .expanded)
        #expect(model.showsModule)
        #expect(model.selectedModule?.moduleID == "notes")

        model.toggleLibrary()
        #expect(model.showsLibrary)

        model.toggle(moduleID: "timer")
        #expect(model.state == .expanded)
        #expect(model.showsModule)
        #expect(model.selectedModule?.moduleID == "timer")
    }

    @Test func inactiveOrUnknownModuleDoesNothing() {
        let model = makeModel()
        model.toggle(moduleID: "calendar")
        #expect(model.state == .closed)

        model.open(focusing: "shelf")
        model.toggle(moduleID: "calendar")
        #expect(model.state == .expanded)
        #expect(model.selectedModule?.moduleID == "shelf")
    }
}
