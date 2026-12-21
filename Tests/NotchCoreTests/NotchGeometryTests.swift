import CoreGraphics
import Testing
@testable import NotchCore

struct NotchGeometryTests {
    // 14" MacBook Pro default resolution.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func computesNotchFromAuxiliaryAreas() throws {
        let geometry = try #require(NotchGeometry(
            screenFrame: screen,
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 662,
            auxiliaryTopRightWidth: 662
        ))
        #expect(geometry.notchRect == CGRect(x: 662, y: 950, width: 188, height: 32))
        #expect(!geometry.isSimulated)
    }

    @Test func respectsScreenOrigin() throws {
        let offsetScreen = screen.offsetBy(dx: -1512, dy: 200)
        let geometry = try #require(NotchGeometry(
            screenFrame: offsetScreen,
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 662,
            auxiliaryTopRightWidth: 662
        ))
        #expect(geometry.notchRect.minX == -850)
        #expect(geometry.notchRect.maxY == offsetScreen.maxY)
    }

    /// The ears reach the menu bar's bottom, where the notch ends; the rounded safe area can stop short.
    @Test func compactHeightFollowsTheMenuBar() throws {
        func geometry(menuBar: CGFloat) throws -> NotchGeometry {
            try #require(NotchGeometry(screenFrame: screen, safeAreaTop: 32, auxiliaryTopLeftWidth: 662, auxiliaryTopRightWidth: 662, menuBarHeight: menuBar))
        }
        #expect(try geometry(menuBar: 33).compactHeight == 33)
        #expect(try geometry(menuBar: 33).notchRect.height == 32)
        // Hidden menu bar, or something unexpected: the safe area.
        #expect(try geometry(menuBar: 0).compactHeight == 32)
        #expect(try geometry(menuBar: 60).compactHeight == 32)
        let layout = NotchLayout(geometry: try geometry(menuBar: 33))
        #expect(layout.bodySize(for: .compact).height == 33)
        #expect(layout.bodySize(for: .closed).height == 32)
    }

    @Test func noNotchWithoutSafeArea() {
        #expect(NotchGeometry(screenFrame: screen, safeAreaTop: 0, auxiliaryTopLeftWidth: 662, auxiliaryTopRightWidth: 662) == nil)
    }

    @Test func noNotchWithoutAuxiliaryAreas() {
        #expect(NotchGeometry(screenFrame: screen, safeAreaTop: 32, auxiliaryTopLeftWidth: nil, auxiliaryTopRightWidth: nil) == nil)
    }

    @Test func simulatedNotchIsCenteredAtTop() {
        let geometry = NotchGeometry.simulated(in: screen)
        #expect(geometry.isSimulated)
        #expect(geometry.notchRect.midX == screen.midX)
        #expect(geometry.notchRect.maxY == screen.maxY)
        #expect(geometry.notchRect.size == NotchGeometry.simulatedSize)
    }

    /// On a notchless screen the virtual notch follows the menu bar: shorter than the MacBook Pro's
    /// camera cutout, and narrower in the same proportion (issue #295).
    @Test func virtualNotchScalesWithTheMenuBar() throws {
        let geometry = try #require(NotchGeometry.virtual(in: screen, menuBarHeight: 24))
        #expect(geometry.isSimulated)
        #expect(geometry.notchRect.height == 24)
        #expect(abs(geometry.notchRect.width - 24 * NotchGeometry.simulatedSize.width / NotchGeometry.simulatedSize.height) < 0.001)
        #expect(geometry.compactHeight == 24)
        #expect(geometry.notchRect.midX == screen.midX)
        #expect(geometry.notchRect.maxY == screen.maxY)
    }

    /// Auto-hide removes the menu bar from `visibleFrame`, but not from the user's Mac: the fallback
    /// height keeps the virtual notch available to shortcuts and active states (PR #297 review).
    @Test func autoHiddenMenuBarUsesFallbackVirtualGeometry() throws {
        let geometry = try #require(NotchGeometry.virtual(in: screen, menuBarHeight: 0, fallbackMenuBarHeight: 24, menuBarAutoHides: true))
        #expect(geometry.notchRect.height == 24)
        #expect(geometry.menuBarAutoHides)

        let shown = try #require(NotchGeometry.virtual(in: screen, menuBarHeight: 24, fallbackMenuBarHeight: 30))
        #expect(shown.notchRect.height == 24)
        #expect(!shown.menuBarAutoHides)

        // During restore `visibleFrame` can still read as hidden; the setting, not that transient
        // height, decides whether the idle pill hides.
        let restoring = try #require(NotchGeometry.virtual(in: screen, menuBarHeight: 0, fallbackMenuBarHeight: 24))
        #expect(restoring.notchRect.height == 24)
        #expect(!restoring.menuBarAutoHides)
    }

    @Test func noVirtualNotchWithoutAnyMenuBarHeight() {
        #expect(NotchGeometry.virtual(in: screen, menuBarHeight: 0) == nil)
    }
}
