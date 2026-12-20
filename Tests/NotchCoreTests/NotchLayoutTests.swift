import AppKit
import Testing
@testable import NotchCore

struct NotchLayoutTests {
    // 14" MacBook Pro default resolution.
    let geometry = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeAreaTop: 32,
        auxiliaryTopLeftWidth: 662,
        auxiliaryTopRightWidth: 662
    )!

    @Test func closedNotchStaysInsideHardwareCutout() {
        let layout = NotchLayout(geometry: geometry)
        #expect(layout.shapeSize(for: .closed) == geometry.notchRect.size)
        #expect(layout.windowFrame(for: .closed) == geometry.notchRect)
    }

    @Test func thePointerAgainstTheTopOfTheScreenIsOnTheNotch() {
        let layout = NotchLayout(geometry: geometry)
        let midX = geometry.notchRect.midX
        for state in NotchState.allCases {
            // Pushed against the top edge, the pointer sits at the screen's maxY: still on the notch.
            #expect(layout.outline(for: state, contains: CGPoint(x: midX, y: geometry.screenFrame.maxY)))
            #expect(!layout.outline(for: state, contains: CGPoint(x: midX, y: geometry.screenFrame.maxY - 300)))
            #expect(!layout.outline(for: state, contains: CGPoint(x: 0, y: geometry.screenFrame.maxY)))
        }
    }

    @Test func statesGrowInOrder() {
        let layout = NotchLayout(geometry: geometry)
        let closed = layout.bodySize(for: .closed)
        let compact = layout.bodySize(for: .compact)
        let expanded = layout.bodySize(for: .expanded)
        #expect(compact.width > closed.width)
        #expect(compact.height == closed.height)
        #expect(expanded.width > compact.width)
        #expect(expanded.height > compact.height)
    }

    @Test(arguments: [24.0, 32.0] as [CGFloat])
    func overflowLeavesSpaceForAnIconAndTwoCharacterCount(notchHeight: CGFloat) {
        let shortNotch = NotchGeometry.simulated(in: geometry.screenFrame,
            size: CGSize(width: geometry.notchRect.width, height: notchHeight))
        var layout = NotchLayout(geometry: shortNotch)
        layout.compactEarReserve = NotchLayout.earCountWidth
        // The 13 pt status mark, 2 pt gap, and room for "9+" with clearance.
        #expect(layout.compactEarContentWidth >= 30)
        #expect(layout.compactEarWidth == 44)
    }

    @MainActor @Test func nativeDropTargetIncludesTopEdgeWithoutMovingContent() throws {
        let screen = CGRect(x: -30_000, y: -30_000, width: 1600, height: 1200)
        let edge = CGPoint(x: screen.midX, y: screen.maxY)
        let existing = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        let controller = NotchWindowController(initialState: .expanded)
        defer { controller.isEnabled = false }
        controller.update(geometry: .simulated(in: screen))
        let panel = try #require(NSApplication.shared.windows.first { $0 is NotchPanel && !existing.contains(ObjectIdentifier($0)) })
        let container = try #require(panel.contentView as? NotchContainerView)
        container.layoutSubtreeIfNeeded()
        #expect(panel.frame.contains(edge))
        #expect(panel.convertToScreen(container.convert(container.content.frame, to: nil)).maxY == edge.y)
    }

    @MainActor @Test func collapsedTargetCatchesADragJumpingBesideTheCameraOnlyWhilePrepared() {
        let layout = NotchLayout(geometry: geometry)
        let edge = CGPoint(x: geometry.notchRect.minX - 30, y: geometry.screenFrame.maxY)
        let closed = NotchPanel.frame(for: layout, state: .closed)
        let prepared = NotchPanel.frame(for: layout, state: .closed, preparesForDrop: true)
        #expect(!closed.contains(edge))
        #expect(prepared.contains(edge))
        #expect(prepared.height == closed.height)
        #expect(!prepared.contains(CGPoint(x: layout.outlineFrame(for: .expanded).maxX, y: edge.y)))
    }

    @Test(arguments: NotchState.allCases)
    func windowFitsStateCenteredAtScreenTop(state: NotchState) {
        let layout = NotchLayout(geometry: geometry)
        let frame = layout.windowFrame(for: state)
        let shape = layout.shapeSize(for: state)
        #expect(frame.midX == geometry.notchRect.midX)
        #expect(frame.maxY == geometry.screenFrame.maxY)
        #expect(shape.width <= frame.width)
        #expect(shape.height <= frame.height)
    }

    @Test func tallPanelIsTallerAndFitsTheContent() {
        let layout = NotchLayout(geometry: geometry)
        let tall = NotchLayout(geometry: geometry, isTall: true)
        #expect(tall.bodySize(for: .expanded).height > layout.bodySize(for: .expanded).height)
        #expect(tall.bodySize(for: .expanded).width == layout.bodySize(for: .expanded).width)
        #expect(tall.bodySize(for: .compact) == layout.bodySize(for: .compact))
        #expect(layout.largestWindowSize.height >= tall.windowFrame(for: .expanded).height)
        #expect(tall.windowFrame(for: .expanded).height < geometry.screenFrame.height)
    }

    @Test func theMissedPeekStripExtendsOnlyTheExpandedOutline() {
        var layout = NotchLayout(geometry: geometry)
        let plainShape = layout.shapeSize(for: .expanded)
        let plainWindow = layout.windowFrame(for: .expanded)
        let compactShape = layout.shapeSize(for: .compact)
        layout.showsMissedPeekStrip = true
        #expect(layout.bodySize(for: .expanded).height == plainShape.height)
        #expect(layout.shapeSize(for: .expanded).height == plainShape.height + NotchLayout.peekStripHeight)
        #expect(layout.windowFrame(for: .expanded).height == plainWindow.height + NotchLayout.peekStripHeight)
        #expect(layout.shapeSize(for: .compact) == compactShape)
        var tall = NotchLayout(geometry: geometry, panelHeight: .tall)
        tall.showsMissedPeekStrip = true
        #expect(layout.largestWindowSize.height >= tall.windowFrame(for: .expanded).height)
    }

    @Test func mediumPanelSitsBetween() {
        let heights = [PanelHeight.regular, .medium, .tall].map {
            NotchLayout(geometry: geometry, panelHeight: $0).bodySize(for: .expanded).height
        }
        #expect(heights[0] < heights[1] && heights[1] < heights[2])
        #expect(NotchLayout(geometry: geometry, panelHeight: .medium).largestWindowSize == NotchLayout(geometry: geometry).largestWindowSize)
        // On a short screen the taller panels give way to keep a third of it free.
        let short = NotchGeometry.simulated(in: CGRect(x: 0, y: 0, width: 1024, height: 330))
        #expect(NotchLayout(geometry: short, panelHeight: .medium).bodySize(for: .expanded).height == 220)
    }

    @Test func expandedPanelFitsNarrowScreens() {
        let narrow = NotchGeometry.simulated(in: CGRect(x: 0, y: 0, width: 500, height: 400))
        let layout = NotchLayout(geometry: narrow)
        #expect(layout.windowFrame(for: .expanded).width <= 500)
    }

    @Test(arguments: NotchState.allCases)
    func notchViewKeepsItsPlaceWhenTheWindowResizes(state: NotchState) {
        // The notch view is laid out once at the largest size; each smaller window must show the
        // same top-center slice of it, so the outline grows from the center, not the left edge.
        let layout = NotchLayout(geometry: geometry)
        let window = layout.windowFrame(for: state)
        let bounds = CGRect(origin: .zero, size: window.size)
        let content = NotchContainerView.contentFrame(in: bounds, contentSize: layout.largestWindowSize)
        let onScreen = content.offsetBy(dx: window.minX, dy: window.minY)
        let largest = layout.windowFrame(for: .expanded)
        #expect(onScreen.midX == largest.midX)
        #expect(onScreen.maxY == largest.maxY)
        #expect(content.width >= window.width && content.height >= window.height)
    }
}

@Test func expandedBodyIsTopCentredInTheContent() {
    let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
    let origin = layout.bodyOrigin(for: .expanded)
    let body = layout.bodySize(for: .expanded)
    #expect(origin.y == 0)
    #expect(abs(origin.x * 2 + body.width - layout.largestWindowSize.width) < 0.001)
}
