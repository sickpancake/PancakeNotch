import AppKit
import Testing
@testable import NotchCore

/// Hiding the notch in full screen, with the keyboard shortcut still opening it (ADR-0030). The notch
/// sits far off every screen and has no modules (no key focus taken), so nothing shows while testing.
@MainActor
struct FullScreenRevealTests {
    func makeController() -> NotchWindowController {
        let controller = NotchWindowController()
        controller.update(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982)))
        return controller
    }

    @Test func theShortcutOpensItAndItHidesAgainOnceClosed() async throws {
        let controller = makeController()
        #expect(controller.isShowing)
        controller.isHiddenForFullScreen = true
        #expect(!controller.isShowing)

        controller.toggle()
        #expect(controller.isShowing)
        #expect(controller.model?.state == .expanded)

        controller.toggle()
        // Still there while it animates closed; hidden at the end.
        #expect(controller.isShowing)
        try await settle(.milliseconds(600)) { !controller.isShowing }
        #expect(!controller.isShowing)
        #expect(controller.model?.state == .closed)
    }

    @Test func leavingFullScreenShowsItAsUsual() {
        let controller = makeController()
        controller.isHiddenForFullScreen = true
        controller.toggle()
        controller.isHiddenForFullScreen = false
        #expect(controller.isShowing)
        controller.toggle()
        // Back in full screen: hidden again, not still opened by the earlier shortcut.
        controller.isHiddenForFullScreen = true
        #expect(!controller.isShowing)
        #expect(controller.model?.state == .closed)
    }

    @Test func anOpenNotchStaysUntilItCloses() async throws {
        let controller = makeController()
        controller.toggle()
        // The user went still while using the open notch: it isn't pulled away.
        controller.isHiddenForFullScreen = true
        #expect(controller.isShowing)
        #expect(controller.model?.state == .expanded)
        controller.toggle()
        try await settle(.milliseconds(600)) { !controller.isShowing }
        #expect(!controller.isShowing)
    }

    @Test func theHideListBlocksTheShortcutToo() {
        let controller = makeController()
        controller.isSuppressed = true
        controller.toggle()
        #expect(!controller.isShowing)
        #expect(controller.model?.state == .closed)
    }
}

/// The notchless-screen presentation: a black pill can stay visible, or stay out of the menu bar until
/// the top edge is touched (issue #295). These windows sit far off screen like the full-screen tests.
@MainActor
struct VirtualNotchVisibilityTests {
    let screen = CGRect(x: -30_000, y: -30_000, width: 1440, height: 900)

    func makeController(state: NotchState? = nil, geometry: NotchGeometry? = nil) -> NotchWindowController {
        let controller = NotchWindowController(initialState: state)
        controller.update(geometry: geometry ?? .simulated(in: screen))
        return controller
    }

    @Test func visibleIsTheDefault() {
        let controller = makeController()
        #expect(controller.isShowing)
    }

    @Test func hoverHidesOnlyTheClosedVirtualNotch() {
        let controller = makeController()
        controller.virtualVisibility = .hover
        #expect(!controller.isShowing)

        let compact = makeController(state: .compact)
        compact.virtualVisibility = .hover
        #expect(compact.isShowing)
    }

    @Test func theShortcutStillOpensAHoverHiddenNotch() {
        let controller = makeController()
        controller.virtualVisibility = .hover
        #expect(!controller.isShowing)
        controller.toggle()
        #expect(controller.isShowing)
        #expect(controller.model?.state == .expanded)
    }

    @Test func theTopEdgeRevealsAndLeavingHidesAgain() {
        let controller = makeController()
        controller.virtualVisibility = .hover
        #expect(!controller.isShowing)
        controller.virtualRevealPointerMoved(at: CGPoint(x: screen.midX, y: screen.maxY - 1))
        #expect(controller.isShowing)
        controller.virtualRevealPointerMoved(at: CGPoint(x: screen.midX, y: screen.maxY - 40))
        #expect(!controller.isShowing)
    }

    @Test func openingAndClosingEndsAHoverReveal() async throws {
        let controller = makeController()
        controller.virtualVisibility = .hover
        controller.virtualRevealPointerMoved(at: CGPoint(x: screen.midX, y: screen.maxY - 1))
        #expect(controller.isShowing)
        controller.toggle()
        #expect(controller.model?.state == .expanded)
        controller.toggle()
        try await settle(.milliseconds(600)) { !controller.isShowing }
        #expect(!controller.isShowing)
    }

    @Test func autoHiddenMenuBarHidesOnlyTheIdlePill() throws {
        let geometry = try #require(NotchGeometry.virtual(in: screen, menuBarHeight: 0, fallbackMenuBarHeight: 24, menuBarAutoHides: true))
        let controller = makeController(geometry: geometry)
        #expect(!controller.isShowing)

        controller.virtualRevealPointerMoved(at: CGPoint(x: screen.midX, y: screen.maxY - 1))
        #expect(controller.isShowing)
        controller.virtualRevealPointerMoved(at: CGPoint(x: screen.midX, y: screen.maxY - 40))
        #expect(!controller.isShowing)

        controller.toggle()
        #expect(controller.isShowing)
        #expect(controller.model?.state == .expanded)

        let compact = makeController(state: .compact, geometry: geometry)
        #expect(compact.isShowing)
    }

    @Test func hoverHidingKeepsTheDragWatcherRunning() {
        let controller = makeController()
        controller.virtualVisibility = .hover
        controller.modules = [FakeModule()]
        #expect(!controller.isShowing)
        #expect(controller.isDragWatcherRunning)

        controller.isEnabled = false
        #expect(!controller.isDragWatcherRunning)
    }

    @Test func aPhysicalNotchNeverUsesTheHoverHiding() throws {
        let controller = NotchWindowController()
        let geometry = try #require(NotchGeometry(
            screenFrame: screen,
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 626,
            auxiliaryTopRightWidth: 626
        ))
        controller.update(geometry: geometry)
        controller.virtualVisibility = .hover
        #expect(controller.isShowing)
    }

    @Test func theTopEdgeTriggerStaysSmallAndCentered() throws {
        let geometry = try #require(NotchGeometry.virtual(in: screen, menuBarHeight: 24))
        let trigger = NotchWindowController.virtualRevealTriggerFrame(geometry: geometry)
        #expect(trigger.height == 2)
        #expect(trigger.midX == screen.midX)
        #expect(trigger.maxY == screen.maxY)
        #expect(trigger.width > geometry.notchRect.width)
    }
}
