import CoreGraphics
import Foundation
import Testing
@testable import NotchCore

/// The editor's page tabs and where a dragged widget lands.
struct HomeEditorPagesTests {
    func layout(_ pages: Int...) -> HomeLayout {
        let kinds: [HomeWidgetKind] = [.clock, .battery, .shelf]
        return HomeLayout(placements: pages.enumerated().map { index, page in
            HomePlacement(kind: kinds[index], size: .small, slot: HomeSlot(page: page, column: 0, row: 0))
        })
    }

    @Test func emptyHomeIsOneTab() {
        let list = HomePageList(layout: HomeLayout(), editing: 0)
        #expect(list.pages == [0])
        #expect(!list.canAddPage) // already blank
        #expect(list.newPage == 1)
    }

    @Test func tabsAreNamedByPlace() {
        let list = HomePageList(layout: layout(0, 2), editing: 2)
        #expect(list.pages == [0, 2])
        #expect(list.number(of: 0) == 1)
        #expect(list.number(of: 2) == 2)
        #expect(list.number(of: 1) == nil)
        #expect(list.others(than: 2) == [0])
        #expect(list.newPage == 1)
        #expect(list.canAddPage)
    }

    @Test func blankPageBeingEditedIsATab() {
        let list = HomePageList(layout: layout(0), editing: 1)
        #expect(list.pages == [0, 1])
        #expect(list.editingIsEmpty)
        #expect(!list.canAddPage)
        #expect(list.newPage == 2)
    }

    @Test func noPlusWhenEveryPageHoldsWidgets() {
        let list = HomePageList(layout: layout(0, 1, 2), editing: 1)
        #expect(list.pages == [0, 1, 2])
        #expect(list.newPage == nil)
        #expect(!list.canAddPage)
    }

    @Test func nearestNonEmptyPage() {
        #expect(HomePageList.nearestNonEmptyPage(to: 1, in: layout(0, 2)) == 0) // tie: the earlier
        #expect(HomePageList.nearestNonEmptyPage(to: 2, in: layout(0, 1)) == 1)
        #expect(HomePageList.nearestNonEmptyPage(to: 0, in: layout(2)) == 2)
        #expect(HomePageList.nearestNonEmptyPage(to: 0, in: HomeLayout()) == nil)
    }

    @Test func outOfRangePageIsClamped() {
        #expect(HomePageList(layout: layout(0), editing: 9).editing == HomeLayout.pageCount - 1)
    }

    // MARK: Landing

    let grid = CGRect(x: 100, y: 50, width: 600, height: 200)

    @Test func landingFollowsTheWidgetsCorner() {
        let cell = HomeWidgetMetrics.cellSize(in: grid.size)
        // Holding a widget by its top-left corner, the pointer over the second column and first row.
        let pointer = CGPoint(x: grid.minX + cell.width + HomeWidgetMetrics.gap + 4, y: grid.minY + 4)
        #expect(HomeDragLanding.slot(pointer: pointer, grab: .zero, grid: grid, page: 1)
                == HomeSlot(page: 1, column: 1, row: 0))
        // Holding it by its middle, the corner is half a cell up and left of the pointer, and snaps to the nearest cell.
        let middle = CGPoint(x: cell.width / 2, y: cell.height / 2)
        let nearStart = CGPoint(x: grid.minX + cell.width / 2 + 4, y: grid.minY + cell.height / 2 + 4)
        #expect(HomeDragLanding.slot(pointer: nearStart, grab: middle, grid: grid, page: 1) == HomeSlot(page: 1, column: 0, row: 0))
        #expect(HomeDragLanding.slot(pointer: pointer, grab: middle, grid: grid, page: 1) == HomeSlot(page: 1, column: 1, row: 0))
    }

    @Test func landingNeedsThePointerNearTheGrid() {
        let cell = HomeWidgetMetrics.cellSize(in: grid.size)
        #expect(HomeDragLanding.slot(pointer: CGPoint(x: grid.midX, y: grid.minY - cell.height), grab: .zero, grid: grid, page: 0) == nil)
        #expect(HomeDragLanding.slot(pointer: CGPoint(x: grid.midX, y: grid.minY - cell.height / 3), grab: .zero, grid: grid, page: 0) != nil)
        #expect(HomeDragLanding.slot(pointer: CGPoint(x: grid.maxX + cell.width, y: grid.midY), grab: .zero, grid: grid, page: 0) == nil)
    }

    // MARK: Edge Page Turns

    @Test func edgeDetectionVerticalAndHorizontal() {
        // Vertical (open notch): top = previous, bottom = next, middle & side gutter = nil.
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.minY + 10), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: true) == .previous)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.maxY - 10), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: true) == .next)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.midY), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: true) == nil)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.maxX + 8, y: grid.maxY - 5), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: true) == nil)
        // Outer margin (panel padding) still counts.
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.maxY + 10), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: true) == .next)

        // Horizontal (app window editor): leading = previous, trailing = next.
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.minX + 10, y: grid.midY), grid: grid, axis: .horizontal, canGoPrevious: true, canGoNext: true) == .previous)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.maxX - 10, y: grid.midY), grid: grid, axis: .horizontal, canGoPrevious: true, canGoNext: true) == .next)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.midY), grid: grid, axis: .horizontal, canGoPrevious: true, canGoNext: true) == nil)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.maxX - 10, y: grid.minY - 10), grid: grid, axis: .horizontal, canGoPrevious: true, canGoNext: true) == nil)
    }

    @Test func edgeDetectionRespectsSinglePageAndBoundaries() {
        // Single-page Home: edges never activate.
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.minY + 4), grid: grid, axis: .vertical, canGoPrevious: false, canGoNext: false) == nil)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.maxY - 4), grid: grid, axis: .vertical, canGoPrevious: false, canGoNext: false) == nil)
        // First page: no wrap backwards.
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.minY + 4), grid: grid, axis: .vertical, canGoPrevious: false, canGoNext: true) == nil)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.maxY - 4), grid: grid, axis: .vertical, canGoPrevious: false, canGoNext: true) == .next)
        // Last page: no wrap forwards.
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.maxY - 4), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: false) == nil)
        #expect(HomeDragLanding.edge(pointer: CGPoint(x: grid.midX, y: grid.minY + 4), grid: grid, axis: .vertical, canGoPrevious: true, canGoNext: false) == .previous)
    }

    @Test func edgeDwellTurnsAfterDelayAndCancelsOnExit() {
        var dwell = HomeDragEdgeDwell()
        #expect(dwell.update(edge: .next, at: 10.0) == HomeDragEdgeDwell.initialDelay)
        #expect(dwell.activeEdge == .next)
        // Pointer jitter inside the same band does not reset the timer.
        #expect(dwell.update(edge: .next, at: 10.2) == nil)
        #expect(dwell.fire(at: 10.39, canContinue: false) == nil)
        let fired = dwell.fire(at: 10.4, canContinue: false)
        #expect(fired?.edge == .next)
        #expect(fired?.nextDelay == nil)
        #expect(dwell.activeEdge == nil)

        // Leaving the edge band before the dwell elapses cancels the pending turn.
        #expect(dwell.update(edge: .previous, at: 20.0) == HomeDragEdgeDwell.initialDelay)
        #expect(dwell.update(edge: nil, at: 20.25) == nil)
        #expect(dwell.activeEdge == nil)
        #expect(dwell.fire(at: 20.5, canContinue: true) == nil)
    }

    @Test func edgeDwellDebouncesRapidSwitchesAndRepeats() {
        var dwell = HomeDragEdgeDwell()
        #expect(dwell.update(edge: .next, at: 0.0) == HomeDragEdgeDwell.initialDelay)
        #expect(dwell.update(edge: .previous, at: 0.2) == HomeDragEdgeDwell.initialDelay)
        #expect(dwell.update(edge: .next, at: 0.35) == HomeDragEdgeDwell.initialDelay)
        #expect(dwell.fire(at: 0.74, canContinue: true) == nil)

        // Settles and turns once; continuing onto a 3rd page uses repeatDelay.
        let first = dwell.fire(at: 0.75, canContinue: true)
        #expect(first?.edge == .next)
        #expect(first?.nextDelay == HomeDragEdgeDwell.repeatDelay)
        #expect(dwell.fire(at: 1.34, canContinue: false) == nil)

        let second = dwell.fire(at: 1.35, canContinue: false)
        #expect(second?.edge == .next)
        #expect(second?.nextDelay == nil)
        #expect(dwell.activeEdge == nil)
    }

    @Test @MainActor func crossPageEdgeTurnAndSingleStepUndo() {
        let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
        let model = NotchViewModel(layout: layout, state: .expanded)
        model.snapshotClock = Date(timeIntervalSince1970: 0)
        let originalSlot = HomeSlot(page: 0, column: 0, row: 0)
        model.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: originalSlot),
            HomePlacement(kind: .battery, size: .small, slot: HomeSlot(page: 1, column: 0, row: 0))
        ])
        model.toggleHome()
        model.beginHomeEditing()
        #expect(model.homePage == 0)

        let area = HomeWidgetMetrics.gridArea(in: layout)
        let edge = HomeDragLanding.edge(
            pointer: CGPoint(x: area.width / 2, y: area.height - 6),
            grid: CGRect(origin: .zero, size: area),
            axis: .vertical,
            canGoPrevious: model.homePage > 0,
            canGoNext: model.homePage + 1 < model.homePages.count
        )
        #expect(edge == .next)
        var dwell = HomeDragEdgeDwell()
        _ = dwell.update(edge: edge, at: 0.0)
        if let fired = dwell.fire(at: HomeDragEdgeDwell.initialDelay, canContinue: false) {
            model.showHomePage(model.homePage + fired.edge.step)
        }
        #expect(model.homePage == 1)

        // Dropping on the destination page records one undo step that restores page and slot.
        let destination = HomeSlot(page: 1, column: 2, row: 0)
        #expect(model.home.edit { $0.moving(.clock, to: destination) } == nil)
        #expect(model.home.layout.placement(of: .clock)?.slot == destination)

        model.undoHomeEdit()
        #expect(model.home.layout.placement(of: .clock)?.slot == originalSlot)
        #expect(!model.home.history.canUndo)
    }
}

/// Adding a widget while looking at a page (even a blank new one) puts it there when it fits.
struct HomeAddingOnPageTests {
    @Test func addsToTheBlankPageInView() throws {
        let layout = HomeLayout.default
        let next = try layout.adding(.battery, preferring: 1).get()
        #expect(next.placement(of: .battery)?.slot.page == 1)
        #expect(next.placement(of: .battery)?.slot.column == 0)
    }

    @Test func fallsBackWhenThePageIsFull() throws {
        var full = HomeLayout()
        for kind in [HomeWidgetKind.nowPlaying, .timer, .agents] {
            full = try full.adding(kind, size: .large, preferring: 0).get()
        }
        #expect(full.placements(onPage: 0).count == 3)
        let next = try full.adding(.clock, preferring: 0).get()
        #expect(next.placement(of: .clock)?.slot.page == 1)
    }

    @Test func withoutAPageItStillTakesTheFirstGap() throws {
        let next = try HomeLayout().adding(.clock).get()
        #expect(next.placement(of: .clock)?.slot == HomeSlot(page: 0, column: 0, row: 0))
    }
}
