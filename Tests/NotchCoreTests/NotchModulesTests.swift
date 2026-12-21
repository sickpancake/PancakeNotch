import AppKit
import SwiftUI
import Testing
@testable import NotchCore

/// A module with an ID, switches for "active" and "wants focus", and counters for what the notch tells it.
@MainActor
final class RankedModule: NotchModule {
    let moduleID: String
    var isActive = false
    var wantsFocus = false
    var hasExtraEar = false
    var hasEars = true
    /// What the module's ear would count with its own "+n" (the Timer's other timers).
    var ownCount = 0
    var canPeek = true
    var acceptsDrags = false
    var keepsDragsBelowMenuBar = false
    var unavailableHomeWidgets: Set<HomeWidgetKind> = []
    var opens = 0
    var closes = 0
    var switchedAway = 0
    var notchClosed = 0
    var holds = false
    var holdsOpen: Bool { holds }
    weak var notch: NotchViewModel?

    init(_ id: String) { moduleID = id }

    func attach(to notch: NotchViewModel?) { self.notch = notch }
    func expandedView(layout: NotchLayout) -> AnyView { AnyView(EmptyView()) }
    var earConfiguration: CompactEarConfiguration? {
        hasEars ? CompactEarConfiguration(hasExtra: hasExtraEar) : nil
    }
    func compactEars(layout: NotchLayout) -> CompactEars? {
        guard hasEars else { return nil }
        // Like the Timer: its own "+n" joins the overflow count only in the ear that shows that count.
        return CompactEars(main: AnyView(EmptyView()), extra: hasExtraEar ? AnyView(EmptyView()) : nil,
                           mergedCount: layout.compactEarReserve > 0 ? ownCount : 0)
    }
    func peekView(layout: NotchLayout) -> AnyView? { canPeek ? AnyView(EmptyView()) : nil }
    func notchDidOpen() { opens += 1 }
    func notchDidClose() { closes += 1 }
    func userSwitchedAway() { switchedAway += 1 }
    func notchWasClosed() { notchClosed += 1 }
    func canAcceptDrag(_ pasteboard: NSPasteboard) -> Bool { acceptsDrags }
    func offersHomeWidget(_ kind: HomeWidgetKind) -> Bool { !unavailableHomeWidgets.contains(kind) }
}

@MainActor
struct NotchModulesTests {
    let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))

    func makeModel(state: NotchState = .closed) -> (NotchViewModel, RankedModule, RankedModule) {
        let model = NotchViewModel(
            layout: layout,
            state: state,
            behavior: NotchBehavior(openDelay: .milliseconds(10), closeDelay: .milliseconds(10)),
            pointerLocation: { CGPoint(x: 756, y: 300) },
            isMissionControlActive: { false }
        )
        let music = RankedModule("nowPlaying")
        let shelf = RankedModule("shelf")
        // Given in the "wrong" order: the arrangement ranks them.
        model.modules = [shelf, music]
        return (model, music, shelf)
    }

    // MARK: Ranking and ears

    @Test func modulesAreRankedByTheArrangement() {
        let (model, _, _) = makeModel()
        #expect(model.rankedModules.map(\.moduleID) == ["nowPlaying", "shelf"])
        #expect(model.selectedModule?.moduleID == "nowPlaying")
    }

    @Test func aLoneActiveModuleFillsBothEars() {
        let (model, music, _) = makeModel()
        music.isActive = true
        music.hasExtraEar = true
        let ears = model.ears(layout: layout)
        #expect(ears.left?.id == "nowPlaying.main")
        #expect(ears.right?.id == "nowPlaying.extra")
    }

    @Test func twoActiveModulesShareTheEarsByRank() {
        let (model, music, shelf) = makeModel()
        music.isActive = true
        music.hasExtraEar = true
        shelf.isActive = true
        let ears = model.ears(layout: layout)
        #expect(ears.left?.id == "nowPlaying.main")
        #expect(ears.right?.id == "shelf.main")
        model.arrangement.swapsEarSides = true
        let swapped = model.ears(layout: layout)
        #expect(swapped.left?.id == "shelf.main")
        #expect(swapped.right?.id == "nowPlaying.main")
    }

    @Test func reorderingChangesWhoGetsTheLeftEar() {
        let (model, music, shelf) = makeModel()
        music.isActive = true
        shelf.isActive = true
        model.arrangement.move("shelf", to: 0)
        #expect(model.ears(layout: layout).left?.id == "shelf.main")
    }

    @Test func withNothingActiveTheCurrentModuleShows() {
        let (model, _, _) = makeModel()
        let ears = model.ears(layout: layout)
        #expect(ears.left?.id == "nowPlaying.main")
        #expect(ears.right == nil)
    }

    @Test func theShrinkAfterAClickStillShowsTheCurrentModule() {
        let (model, _, _) = makeModel()
        model.open()
        #expect(model.state == .expanded)
        model.tap()
        #expect(model.state == .compact)
        #expect(model.ears(layout: model.layout).left?.id == "nowPlaying.main")
    }

    @Test func aStripWithNothingActiveShowsNoEars() {
        let (model, music, _) = makeModel()
        #expect(model.peek(music, for: .seconds(3)))
        #expect(model.state == .compact)
        let ears = model.ears(layout: model.layout)
        #expect(ears.left == nil)
        #expect(ears.right == nil)
    }

    @Test func aStripKeepsTheActiveModulesEars() {
        let (model, music, shelf) = makeModel()
        shelf.isActive = true
        #expect(model.peek(music, for: .seconds(3)))
        #expect(model.ears(layout: model.layout).left?.id == "shelf.main")
    }

    @Test func aModuleWithoutEarsLeavesItsSideToTheNext() {
        let (model, music, shelf) = makeModel()
        let third = RankedModule("third")
        model.modules.append(third)
        music.isActive = true
        music.hasEars = false
        shelf.isActive = true
        third.isActive = true
        let ears = model.ears(layout: layout)
        #expect(ears.left?.id == "shelf.main")
        #expect(ears.right?.id == "third.main")
    }

    @Test func anActiveModuleMakesTheNotchRestCompact() {
        let (model, music, _) = makeModel()
        #expect(model.restingState == .closed)
        music.isActive = true
        model.activityChanged()
        #expect(model.restingState == .compact)
        #expect(model.state == .compact)
        music.isActive = false
        model.activityChanged()
        #expect(model.state == .closed)
    }

    // MARK: Opening and switching

    @Test func opensOnTheModuleThatWantsFocus() {
        let (model, music, shelf) = makeModel()
        model.select("shelf")
        music.wantsFocus = true
        model.open()
        #expect(model.selectedModule === music)
        #expect(music.opens == 1)
        #expect(shelf.opens == 0)
    }

    @Test func otherwiseOpensWhereTheUserWasLast() {
        let (model, _, shelf) = makeModel()
        model.select("shelf")
        model.open()
        #expect(model.selectedModule === shelf)
    }

    @Test func switchingTellsBothModules() {
        let (model, music, shelf) = makeModel()
        model.open()
        model.select("shelf")
        #expect(music.closes == 1)
        #expect(music.switchedAway == 1)
        #expect(music.notchClosed == 0)
        #expect(shelf.notchClosed == 0)
        #expect(shelf.opens == 1)
        #expect(model.entrance == .slide(forward: true))
        model.select("nowPlaying")
        #expect(model.entrance == .slide(forward: false))
        #expect(shelf.closes == 1)
        #expect(music.opens == 2)
    }

    @Test func closingTellsOnlyTheShownModuleItsPageWentAway() {
        let (model, music, shelf) = makeModel()
        model.open()
        model.close()
        #expect(music.closes == 1)
        #expect(shelf.closes == 0)
    }

    @Test func closingTellsEveryModuleTheNotchClosed() {
        let (model, music, shelf) = makeModel()
        model.open()
        model.select("shelf")
        model.close()
        #expect(music.notchClosed == 1)
        #expect(shelf.notchClosed == 1)
    }

    @Test func theMenuReplacesTheModuleAndEscLeavesIt() throws {
        let (model, music, _) = makeModel()
        model.open()
        model.toggleHome()
        #expect(model.showsHome)
        #expect(music.closes == 1)
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        ))
        #expect(model.handleKey(escape))
        #expect(!model.showsHome)
        #expect(model.state == .expanded)
        #expect(music.opens == 2)
    }

    static func key(_ digit: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: digit, charactersIgnoringModifiers: digit, isARepeat: false, keyCode: keyCode
        )
    }

    /// 1–9 pick the module with that number on the Modules page, 0 goes Home (#131).
    @Test func numberKeysJumpBetweenModules() throws {
        let (model, music, shelf) = makeModel()
        model.open()
        #expect(model.handleKey(try #require(Self.key("2", keyCode: 19))))
        #expect(model.selectedModule === shelf)
        #expect(model.handleKey(try #require(Self.key("1", keyCode: 18))))
        #expect(model.selectedModule === music)
        // Only two modules: 3 is no one's.
        #expect(!model.handleKey(try #require(Self.key("3", keyCode: 20))))
        #expect(model.selectedModule === music)
        // ⌘2 isn't a switch.
        #expect(!model.handleKey(try #require(Self.key("2", keyCode: 19, modifiers: .command))))
        #expect(model.selectedModule === music)
        #expect(model.handleKey(try #require(Self.key("0", keyCode: 29))))
        #expect(model.showsHome)
        // From Home, a digit goes straight to its module.
        #expect(model.handleKey(try #require(Self.key("2", keyCode: 19))))
        #expect(!model.showsHome)
        #expect(model.selectedModule === shelf)
    }

    /// The numbers match the Modules page, which numbers switched-off modules too.
    @Test func numberKeysKeepModulesPageNumbers() throws {
        let (model, music, shelf) = makeModel()
        let timer = RankedModule("timer")
        model.modules = [shelf, music, timer]
        model.open()
        // Timer is 5th on the Modules page; 3 and 4 are switched off.
        #expect(model.handleKey(try #require(Self.key("5", keyCode: 23))))
        #expect(model.selectedModule === timer)
        #expect(!model.handleKey(try #require(Self.key("3", keyCode: 20))))
        #expect(model.selectedModule === timer)
    }

    /// The tab tips show the same key the keyboard uses, and none past the ninth (#161).
    @Test func tabTipsShowTheKeyThatWorks() throws {
        let (model, _, _) = makeModel()
        let timer = RankedModule("timer")
        model.modules.append(timer)
        #expect(model.numberKey(for: "shelf") == 2)
        #expect(model.numberKey(for: "timer") == 5)
        // A tenth place has no key, and its key press finds nothing.
        model.arrangement.order = (1...9).map { "gone\($0)" } + ["timer", "nowPlaying", "shelf"]
        #expect(model.numberKey(for: "timer") == nil)
        model.open()
        #expect(!model.handleKey(try #require(Self.key("1", keyCode: 18))))
        #expect(model.selectedModule !== timer)
    }

    @Test func clickingOpenTakesTheKeys() {
        let (model, _, _) = makeModel()
        var requests = 0
        model.requestKeyFocus = { requests += 1 }
        model.tap()
        #expect(model.state == .expanded)
        #expect(requests == 1)
    }

    /// A number pressed while editing Home finishes the edit but keeps the keys in the notch.
    @Test func aNumberWhileEditingHomeKeepsTheKeys() throws {
        let (model, _, shelf) = makeModel()
        var requests = 0, releases = 0
        model.requestKeyFocus = { requests += 1 }
        model.releaseKeyFocus = { releases += 1 }
        model.open()
        model.toggleHome()
        model.beginHomeEditing()
        #expect(model.isEditingHome)
        #expect(model.handleKey(try #require(Self.key("2", keyCode: 19))))
        #expect(!model.isEditingHome)
        #expect(model.selectedModule === shelf)
        #expect(releases == 0)
        #expect(requests >= 1)
    }

    /// While a module holds the notch open (the tabs hide), numbers don't switch away from it.
    @Test func numberKeysWaitWhileAModuleHoldsTheNotch() throws {
        let (model, music, _) = makeModel()
        model.open()
        music.holds = true
        #expect(!model.handleKey(try #require(Self.key("2", keyCode: 19))))
        #expect(model.selectedModule === music)
    }

    @Test func clickingOpenWithNoModulesLeavesTheKeys() {
        let (model, _, _) = makeModel()
        model.modules = []
        var requests = 0
        model.requestKeyFocus = { requests += 1 }
        model.tap()
        #expect(requests == 0)
    }

    @Test func zeroDoesNothingWithTabsOnly() throws {
        let (model, _, _) = makeModel()
        model.arrangement.navigation = .tabs
        model.open()
        #expect(!model.handleKey(try #require(Self.key("0", keyCode: 29))))
        #expect(!model.showsHome)
    }

    /// Home doesn't go away when a module is switched off under it (ADR-0042); leaving Home then shows
    /// the module that's left.
    @Test func removingAModuleUnderHomeKeepsHome() {
        let (model, _, shelf) = makeModel()
        model.open()
        model.toggleHome()
        model.modules = [shelf]
        #expect(model.showsHome)
        #expect(model.selectedModule === shelf)
        model.toggleHome()
        #expect(!model.showsHome)
        #expect(model.selectedModule === shelf)
        #expect(shelf.opens == 1)
    }

    @Test func aScrollThatBeganBeforeOpeningDoesntSwitch() throws {
        let (model, _, _) = makeModel()
        let began = try #require(Self.scroll(phase: .began))
        model.handleScroll(began, at: .zero)
        model.open()
        let moved = try #require(Self.scroll(phase: .changed))
        #expect(!model.handleScroll(moved, at: .zero))
        #expect(model.selectedModule?.moduleID == "nowPlaying")
        // The same swipe started on the open notch switches.
        #expect(model.handleScroll(began, at: .zero))
        #expect(model.selectedModule?.moduleID == "shelf")
    }

    /// A trackpad scroll event that moves 60 points sideways.
    static func scroll(phase: CGScrollPhase) -> NSEvent? {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 60, wheel3: 0) else { return nil }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 60)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        return NSEvent(cgEvent: event)
    }

    @Test func picksFromTheMenuCloseIt() {
        let (model, _, shelf) = makeModel()
        model.open()
        model.toggleHome()
        model.select("shelf")
        #expect(!model.showsHome)
        #expect(model.selectedModule === shelf)
        #expect(shelf.opens == 1)
    }

    @Test func swipingWalksTheBarAndStopsAtTheEnds() {
        let (model, _, shelf) = makeModel()
        model.open()
        #expect(model.strip == [.library, .home, .module("nowPlaying"), .module("shelf")])
        model.showAdjacentPlace(forward: false)
        #expect(model.currentPlace == .home)
        model.showAdjacentPlace(forward: false)
        #expect(model.currentPlace == .library)
        model.showAdjacentPlace(forward: false)
        #expect(model.currentPlace == .library)
        model.showAdjacentPlace(forward: true)
        #expect(model.currentPlace == .home)
        model.showAdjacentPlace(forward: true)
        #expect(model.selectedModule?.moduleID == "nowPlaying")
        #expect(model.showsModule)
        model.showAdjacentPlace(forward: true)
        #expect(model.selectedModule === shelf)
        model.showAdjacentPlace(forward: true)
        #expect(model.selectedModule === shelf)
    }

    @Test func tabsShowFavoritesAndTheCurrentModuleVisitsBesideTheCamera() {
        let (model, _, _) = makeModel()
        model.open()
        model.arrangement.favorites = ["nowPlaying"]
        #expect(model.tabModules.map(\.moduleID) == ["nowPlaying"])
        model.select("shelf")
        // The bar stays a map: Shelf gets no tab of its own, its icon shows just right of the camera.
        #expect(model.tabModules.map(\.moduleID) == ["nowPlaying"])
        #expect(model.visitingModule?.moduleID == "shelf")
        model.arrangement.navigation = .tabs
        #expect(model.tabModules.count == 2)
        #expect(model.visitingModule == nil)
    }

    @Test func aDragGoesToTheModuleThatTakesIt() {
        let (model, music, shelf) = makeModel()
        shelf.acceptsDrags = true
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("NotchModulesTests"))
        #expect(model.module(accepting: pasteboard) === shelf)
        model.dragApproached(pasteboard)
        #expect(model.state == .expanded)
        #expect(model.selectedModule === shelf)
        #expect(music.opens == 0)
    }

    @Test func shelfDragFloorDoesNotDependOnWhichModuleReceivesTheDrop() {
        let (model, selected, shelf) = makeModel()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        shelf.keepsDragsBelowMenuBar = true
        selected.acceptsDrags = true
        #expect(model.dragFloor(for: pasteboard) == nil) // Only the selected module accepts.
        shelf.acceptsDrags = true
        #expect(model.module(accepting: pasteboard) === selected)
        #expect(model.dragFloor(for: pasteboard) == layout.geometry.notchRect.minY - 6)
        shelf.keepsDragsBelowMenuBar = false // Allow Mission Control.
        #expect(model.dragFloor(for: pasteboard) == nil)
    }

    @Test func removingTheShownModuleShowsAnother() {
        let (model, music, shelf) = makeModel()
        model.open()
        model.modules = [shelf]
        #expect(music.notch == nil)
        #expect(music.closes == 1)
        #expect(model.selectedModule === shelf)
        #expect(shelf.opens == 1)
    }

    // MARK: Peek

    @Test func aPeekGrowsTheCompactNotchForAMoment() async throws {
        let (model, music, _) = makeModel()
        model.peek(music, for: .milliseconds(30))
        #expect(model.layout.isPeeking)
        #expect(model.state == .compact)
        #expect(model.layout.bodySize(for: .compact).height == layout.geometry.compactHeight + NotchLayout.peekStripHeight)
        try await settle(.milliseconds(400)) { !model.layout.isPeeking && model.state == .closed }
        #expect(!model.layout.isPeeking)
        #expect(model.state == .closed)
    }

    @Test func noPeekWithoutAStrip() {
        let (model, music, _) = makeModel()
        music.canPeek = false
        model.peek(music, for: .seconds(3))
        #expect(!model.layout.isPeeking)
        #expect(model.state == .closed)
    }

    @Test func removingThePeekingModuleEndsThePeek() {
        let (model, music, shelf) = makeModel()
        model.peek(music, for: .seconds(3))
        #expect(model.layout.isPeeking)
        model.modules = [shelf]
        #expect(!model.layout.isPeeking)
    }

    @Test func aNewPeekKeepsItsStripWhileTheOldOneSlidesAway() async throws {
        let (model, music, _) = makeModel()
        model.peek(music, for: .milliseconds(20))
        try await Task.sleep(for: .milliseconds(60))
        model.peek(music, for: .seconds(3))
        try await Task.sleep(for: .milliseconds(600))
        #expect(model.layout.isPeeking)
        #expect(model.peekModuleID == "nowPlaying")
    }

    @Test func noPeekWhileOpen() {
        let (model, music, _) = makeModel()
        model.open()
        model.peek(music, for: .seconds(3))
        #expect(!model.layout.isPeeking)
    }
}

@MainActor
struct ModuleArrangementTests {
    @Test func defaultsPutNowPlayingFirst() {
        let arrangement = ModuleArrangement()
        #expect(arrangement.order == ["nowPlaying", "shelf", "agents", "aiUsage", "timer", "keepAwake", "notes", "calendar", "github"])
        #expect(arrangement.isFavorite("shelf"))
        #expect(arrangement.navigation == .tabsAndMenu)
        #expect(!arrangement.swapsEarSides)
    }

    @Test func movesAndKeepsItInUserDefaults() throws {
        let suite = "ModuleArrangementTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let arrangement = ModuleArrangement(defaults: defaults)
        arrangement.move("shelf", to: 0)
        arrangement.toggleFavorite("nowPlaying")
        arrangement.navigation = .menu
        let again = ModuleArrangement(defaults: defaults)
        #expect(again.order == ["shelf", "nowPlaying", "agents", "aiUsage", "timer", "keepAwake", "notes", "calendar", "github"])
        #expect(!again.isFavorite("nowPlaying"))
        #expect(again.navigation == .menu)
    }

    @Test func newModulesJoinAtTheEnd() throws {
        let suite = "ModuleArrangementTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["shelf"], forKey: "modules.order")
        #expect(ModuleArrangement(defaults: defaults).order == ["shelf", "nowPlaying", "agents", "aiUsage", "timer", "keepAwake", "notes", "calendar", "github"])
    }

    @Test func aNewFavoriteRanksJustBelowTheOtherFavorites() {
        let arrangement = ModuleArrangement()
        arrangement.favorites = ["nowPlaying", "shelf", "agents"]
        arrangement.toggleFavorite("keepAwake")
        #expect(arrangement.order == ["nowPlaying", "shelf", "agents", "keepAwake", "aiUsage", "timer", "notes", "calendar", "github"])
        // Already above the last favorite: it stays put rather than dropping down.
        arrangement.favorites = ["nowPlaying", "notes"]
        arrangement.toggleFavorite("shelf")
        #expect(arrangement.order == ["nowPlaying", "shelf", "agents", "keepAwake", "aiUsage", "timer", "notes", "calendar", "github"])
        // Removing a favorite leaves the order alone.
        arrangement.toggleFavorite("shelf")
        #expect(arrangement.order == ["nowPlaying", "shelf", "agents", "keepAwake", "aiUsage", "timer", "notes", "calendar", "github"])
        // Never into #1 or #2 (the spots beside the notch): with no favorites yet it goes to #3.
        arrangement.favorites = []
        arrangement.toggleFavorite("timer")
        #expect(arrangement.order == ["nowPlaying", "shelf", "timer", "agents", "keepAwake", "aiUsage", "notes", "calendar", "github"])
    }

    @Test func switchedOffFavoritesDontHoldANewFavoriteDown() {
        let arrangement = ModuleArrangement()
        arrangement.favorites = ["nowPlaying", "shelf", "notes"]
        let on: Set = ["nowPlaying", "shelf", "agents", "aiUsage", "timer", "keepAwake"]
        arrangement.toggleFavorite("timer", switchedOn: on)
        #expect(arrangement.order == ["nowPlaying", "shelf", "timer", "agents", "aiUsage", "keepAwake", "notes", "calendar", "github"])
    }

    @Test func moveByOneIsClamped() {
        let arrangement = ModuleArrangement()
        arrangement.move("nowPlaying", by: -1)
        #expect(arrangement.order == ["nowPlaying", "shelf", "agents", "aiUsage", "timer", "keepAwake", "notes", "calendar", "github"])
        arrangement.move("nowPlaying", by: 1)
        #expect(arrangement.order == ["shelf", "nowPlaying", "agents", "aiUsage", "timer", "keepAwake", "notes", "calendar", "github"])
        arrangement.move("nowPlaying", by: 5)
        #expect(arrangement.order == ["shelf", "agents", "aiUsage", "timer", "keepAwake", "notes", "nowPlaying", "calendar", "github"])
    }
}

struct NotchSwipeTrackerTests {
    @Test func aLongEnoughSidewaysSwipeCountsOnce() {
        var tracker = NotchSwipeTracker()
        var first = tracker.handle(phase: .began, deltaX: -10, deltaY: 0, isPrecise: true)
        #expect(first == nil)
        first = tracker.handle(phase: .changed, deltaX: -30, deltaY: 2, isPrecise: true)
        #expect(first == true)
        let again = tracker.handle(phase: .changed, deltaX: -60, deltaY: 0, isPrecise: true)
        #expect(again == nil)
    }

    @Test func fingersRightGoBack() {
        var tracker = NotchSwipeTracker()
        _ = tracker.handle(phase: .began, deltaX: 20, deltaY: 0, isPrecise: true)
        let result = tracker.handle(phase: .changed, deltaX: 20, deltaY: 0, isPrecise: true)
        #expect(result == false)
    }

    @Test func verticalScrollsAndMouseWheelsDontCount() {
        var tracker = NotchSwipeTracker()
        _ = tracker.handle(phase: .began, deltaX: 10, deltaY: 40, isPrecise: true)
        let vertical = tracker.handle(phase: .changed, deltaX: 30, deltaY: 40, isPrecise: true)
        #expect(vertical == nil)
        var wheel = NotchSwipeTracker()
        _ = wheel.handle(phase: .began, deltaX: 50, deltaY: 0, isPrecise: false)
        let mouse = wheel.handle(phase: .changed, deltaX: 50, deltaY: 0, isPrecise: false)
        #expect(mouse == nil)
    }

    @Test func aNewGestureCanSwitchAgain() {
        var tracker = NotchSwipeTracker()
        _ = tracker.handle(phase: .began, deltaX: -40, deltaY: 0, isPrecise: true)
        _ = tracker.handle(phase: .ended, deltaX: 0, deltaY: 0, isPrecise: true)
        _ = tracker.handle(phase: .began, deltaX: -20, deltaY: 0, isPrecise: true)
        let second = tracker.handle(phase: .changed, deltaX: -20, deltaY: 0, isPrecise: true)
        #expect(second == true)
    }

    @Test func ignoredGesturesStayIgnored() {
        var tracker = NotchSwipeTracker()
        tracker.ignoreCurrentGesture()
        let result = tracker.handle(phase: .changed, deltaX: -80, deltaY: 0, isPrecise: true)
        #expect(result == nil)
    }
}
