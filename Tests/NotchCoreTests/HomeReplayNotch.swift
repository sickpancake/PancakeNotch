import AppKit
import Testing
@testable import NotchCore

/// Replays of two bugs a model of Home's navigation found: both must stay fixed.
@MainActor struct HomeReplayNotch {
    func model() -> NotchViewModel {
        let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
        let model = NotchViewModel(layout: layout)
        model.modules = [RankedModule("timer")]
        model.home.opening = .home
        return model
    }

    /// Choosing tabs only while Home shows goes back to a module.
    @Test func tabsWhileHomeIsOpen() async {
        let m = model()
        m.open()
        #expect(m.showsHome)
        m.arrangement.navigation = .tabs
        for _ in 0..<5 { await Task.yield() }
        #expect(!m.showsHome)
        #expect(m.selectedModule?.moduleID == "timer")
        // And back: Home can be opened again once it's available.
        m.arrangement.navigation = .tabsAndMenu
        for _ in 0..<5 { await Task.yield() }
        m.toggleHome()
        #expect(m.showsHome)
    }

    /// Emptying the page that shows falls back to a page that exists.
    @Test func removingCurrentPage() {
        let m = model()
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: HomeSlot(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: HomeSlot(page: 1, column: 0, row: 0))
        ])
        m.open()
        m.showHomePage(1)
        #expect(m.homePage == 1)
        m.home.layout = m.home.layout.removing(.battery)
        #expect(m.homePage == 0)
        // The arrow keys and scrolling still work from there.
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: HomeSlot(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: HomeSlot(page: 1, column: 0, row: 0))
        ])
        m.showHomePage(1)
        #expect(m.homePage == 1)
    }
}

extension HomeReplayNotch {
    /// RememberedPage trace: open Home, second page, module, remove last module.
    @Test func lastModuleRemovalKeepsHomePage() {
        let m = model()
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 1, column: 0, row: 0))
        ])
        m.open(); m.showHomePage(1); m.toggleHome(); m.modules = []
        #expect(m.showsHome)
        #expect(m.homePage == 1)
    }
    @Test func waitingWinsAndWidgetOpensModule() {
        let m = model(), waiting = WaitingModule("agents")
        waiting.waitsForYou = true
        m.modules.append(waiting)
        m.open()
        #expect(!m.showsHome)
        #expect(m.selectedModule?.moduleID == "agents")
        m.toggleHome(); m.openFromHome(.stopwatch)
        #expect(!m.showsHome)
        #expect(m.selectedModule?.moduleID == "timer")
        m.close(); m.home.opening = .lastModule; waiting.waitsForYou = false
        m.open(); #expect(!m.showsHome)
    }
    @Test func tabsWithNoModulesShowsPlaceholder() {
        let m = model(); m.arrangement.navigation = .tabs; m.modules = []; m.open()
        #expect(!m.showsHome); #expect(m.selectedModule == nil)
    }
}

extension HomeReplayNotch {
    @Test func callbacksBalanceAcrossHomeAndRemoval() {
        let m = model(), a = RankedModule("timer"), b = RankedModule("shelf")
        m.modules = [a,b]; m.home.opening = .lastModule
        m.open(); #expect(a.opens - a.closes == 1)
        m.toggleHome(); #expect(a.opens == a.closes)
        m.openFromHome(.shelf); #expect(b.opens - b.closes == 1)
        m.select("timer"); #expect(b.opens == b.closes); #expect(a.opens - a.closes == 1)
        m.modules = [b]; #expect(a.opens == a.closes); #expect(b.opens - b.closes == 1)
        m.close(); #expect(b.opens == b.closes)
    }
    /// Home comes back on the page it was left on; if that page is gone, on the nearest one.
    @Test func reopenAndToggleKeepThePage() {
        let m = model()
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 2, column: 0, row: 0))
        ])
        m.open(); m.showHomePage(1); m.close(); m.open(); #expect(m.homePage == 1)
        m.toggleHome(); m.toggleHome(); #expect(m.homePage == 1)
        m.close(); m.home.layout = m.home.layout.removing(.battery)
        m.open(); #expect(m.homePage == 0)
    }

    /// The remembered page is the stored page the person was looking at, not only its place after
    /// earlier empty pages disappear; emptying it chooses the nearest page left.
    @Test func removingPagesKeepsIdentityAndChoosesNearest() async {
        let m = model()
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 1, column: 0, row: 0)),
            HomePlacement(kind: .timer, size: .small, slot: .init(page: 2, column: 0, row: 0))
        ])
        m.open(); m.showHomePage(1)
        #expect(m.homePages[m.homePage] == 1)
        let threePages = m.home.layout
        m.home.layout = threePages.removing(.clock)
        for _ in 0..<5 { await Task.yield() }
        #expect(m.homePages[m.homePage] == 1)
        m.home.layout = threePages
        for _ in 0..<5 { await Task.yield() }
        m.home.layout = threePages.removing(.battery)
        for _ in 0..<5 { await Task.yield() }
        #expect(m.homePages[m.homePage] == 0)
    }

    /// A saved sparse layout starts on its only page; filling an earlier page later doesn't pull Home
    /// away from it.
    @Test func initiallySparseHomeKeepsItsOnlyPage() async {
        let settings = HomeSettings()
        settings.layout = HomeLayout(placements: [
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 2, column: 0, row: 0))
        ])
        let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
        let m = NotchViewModel(layout: layout, home: settings)
        m.modules = [RankedModule("timer")]
        m.home.opening = .home
        m.open()
        #expect(m.homePages[m.homePage] == 2)
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 2, column: 0, row: 0))
        ])
        for _ in 0..<5 { await Task.yield() }
        #expect(m.homePages[m.homePage] == 2)
    }

    /// Once Home has fallen back because its page went away, putting a widget back later must not
    /// jump away from the fallback page.
    @Test func readdingARemovedPageDoesNotResurrectIt() async {
        let m = model()
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 1, column: 0, row: 0))
        ])
        m.open(); m.showHomePage(1)
        m.home.layout = m.home.layout.removing(.battery)
        #expect(m.homePage == 0)
        for _ in 0..<5 { await Task.yield() }
        m.home.layout = HomeLayout(placements: [
            HomePlacement(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            HomePlacement(kind: .battery, size: .small, slot: .init(page: 1, column: 0, row: 0))
        ])
        #expect(m.homePage == 0)
    }
}


extension HomeReplayNotch {
    // Model paths: Settings(idle), Select, Open; targeted and waiting opens still win.
    @Test(arguments: [true, false]) func idleLastModuleUsesHomeWhenAvailable(tabs: Bool) {
        let m = model(), idle = WaitingModule("idle")
        idle.isIdleForOpening = true
        m.modules = [idle]
        m.home.opening = .lastModule
        m.arrangement.navigation = tabs ? .tabs : .tabsAndMenu
        m.open()
        #expect(m.showsHome == !tabs)
        #expect(m.selectedModule?.moduleID == "idle")
    }

    @Test func focusAndWaitingBeatIdleFallback() {
        let m = model(), idle = WaitingModule("idle"), active = WaitingModule("active")
        idle.isIdleForOpening = true
        active.wantsFocus = true
        m.modules = [idle, active]
        m.home.opening = .lastModule
        m.open()
        #expect(!m.showsHome)
        #expect(m.selectedModule?.moduleID == "active")
        m.close()
        active.wantsFocus = false
        active.waitsForYou = true
        m.select("idle")
        m.open()
        #expect(!m.showsHome)
        #expect(m.selectedModule?.moduleID == "active")
        m.close()
        m.open(focusing: "idle")
        #expect(!m.showsHome)
        #expect(m.selectedModule?.moduleID == "idle")
    }
}

extension HomeReplayNotch {
    @Test func editingHoldsAndStopsWidgets() {
        let m = model(); m.open(); m.beginHomeEditing()
        defer { m.endHomeEditing() }
        #expect(m.isEditingHome && m.isHeld)
        #expect(m.showsModuleBar)
        #expect(!m.homeIsLive(onPage: 0))
        m.hoverChanged(false)
        #expect(m.state == .expanded)
        m.openFromHome(.timer)
        #expect(m.showsHome)
        m.endHomeEditing()
        #expect(!m.isHeld)
    }
    @Test func editingEndsAcrossLifecycle() {
        let m = model()
        m.open(); m.beginHomeEditing(); m.showsHomePicker = true; m.close()
        #expect(!m.isEditingHome && !m.showsHomePicker)
        m.open(); m.beginHomeEditing(); m.select("timer")
        #expect(!m.isEditingHome && !m.showsHome)
        m.toggleHome(); m.beginHomeEditing(); m.keyFocusLost()
        #expect(!m.isEditingHome)
        m.beginHomeEditing(); m.openForAttention(focusing: "timer")
        #expect(!m.isEditingHome && !m.showsHome)
        m.toggleHome(); m.beginHomeEditing(); m.isOnScreen = false
        #expect(!m.isEditingHome)
    }
    @Test func editingEscapeAndEmptyPage() {
        let m = model(); m.home.layout = HomeLayout(); m.open(); m.beginHomeEditing()
        #expect(m.homePages == [0])
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                     isARepeat: false, keyCode: 53)!
        #expect(m.handleKey(escape))
        #expect(!m.isEditingHome && m.showsHome)
    }

    /// ⌘Z and ⇧⌘Z step the shared Home history while editing in the notch (issue #135); plain Z and
    /// keys after editing ends are not the notch's.
    @Test func editingUndoRedoKeys() {
        let m = model()
        m.home.layout = HomeLayout(placements: [.init(kind: .clock, size: .small, slot: .init(page: 0, column: 0, row: 0))])
        m.open(); m.beginHomeEditing()
        m.home.edit { $0.resizing(.clock, to: .medium) }
        func key(_ modifiers: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                             windowNumber: 0, context: nil, characters: "z", charactersIgnoringModifiers: "z",
                             isARepeat: false, keyCode: 6)!
        }
        #expect(m.handleKey(key(.command)))
        #expect(m.home.layout.placement(of: .clock)?.size == .small)
        #expect(m.handleKey(key([.command, .shift])))
        #expect(m.home.layout.placement(of: .clock)?.size == .medium)
        // An empty history: ⌘Z is still the notch's key and a no-op; plain Z is not.
        let m2 = model()
        m2.open(); m2.beginHomeEditing()
        let before = m2.home.layout
        #expect(m2.handleKey(key(.command)))
        #expect(m2.home.layout == before)
        #expect(!m2.handleKey(key([])))
        m2.endHomeEditing()
        #expect(!m2.handleKey(key(.command)))
    }
}

extension HomeReplayNotch {
    @Test func editingPreservesSparsePageAndSaves() {
        let m = model()
        m.home.layout = HomeLayout(placements: [.init(kind: .clock, size: .small, slot: .init(page: 2, column: 0, row: 0))])
        m.open(); m.beginHomeEditing()
        #expect(m.homePages[m.homePage] == 2)
        #expect(m.home.edit { $0.resizing(.clock, to: .medium) } == nil)
        #expect(m.home.layout.placement(of: .clock)?.size == .medium)
        m.endHomeEditing()
        #expect(m.homePages[m.homePage] == 2)
    }

    /// A click in the open notch's gaps (it reaches `tap`) and the Home button both finish editing; the
    /// notch stays open on Home.
    @Test func clickAwayAndHomeButtonFinishEditing() {
        let m = model(); m.open(); m.beginHomeEditing()
        m.tap()
        #expect(!m.isEditingHome && m.showsHome && m.state == .expanded)
        m.beginHomeEditing()
        m.toggleHome()
        #expect(!m.isEditingHome && m.showsHome && m.state == .expanded)
    }
}
