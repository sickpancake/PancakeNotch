import AgentsCore
import CalendarCore
import Foundation
import GitHubCore
import KeepAwakeCore
import NotesCore
import Learn
import ModuleNowPlaying
import ModuleShelf
import NotchCore
import NowPlayingCore
import Observation
import Stats
import TimerCore

/// Which page the app window shows, and the lesson open on Learn. Lives with the app so menus and
/// the notch can open the window on a particular page.
@MainActor
@Observable
final class AppNavigation {
    var section: AppSection = .overview
    /// The lesson shown on Learn; other pages pick one before switching there.
    var lesson: LessonID = .basics
    /// Where the window goes when the welcome ends; Home unless the welcome asked for Learn.
    var sectionAfterWelcome: AppSection = .overview

    /// A module whose card the Modules page shows next, with its settings open while it's on (the notch's
    /// Library and right-click menus, ADR-0045). The page clears it once it's there.
    var focusedModule: String?
    /// Whether `focusedModule` opens its settings too; a search for the module itself shows just the card.
    private(set) var focusShowsSettings = true
    /// Goes up on every request, so asking for the same card again scrolls to it again.
    private(set) var moduleFocusRequest = 0

    /// The ⌘K search over the window (ADR-0047).
    let search: AppSearch
    /// The row a search result points at (`.searchTarget(id)`): it scrolls into view and lights up once.
    private(set) var target: String?
    /// Goes up on every pick, so picking the same row again lights it up again.
    private(set) var targetRequest = 0
    @ObservationIgnored private var targetClaimed = true
    @ObservationIgnored private var targetExpiresAt: ContinuousClock.Instant = .now
    /// How long a picked row may take to show (a sheet opening, a page scrolling) before it no longer lights up.
    @ObservationIgnored var targetLifetime: Duration = .seconds(2)

    init(defaults: UserDefaults = .standard) {
        search = AppSearch(defaults: defaults)
    }

    /// Opens a lesson on Learn.
    func open(_ lesson: LessonID) {
        self.lesson = lesson
        section = .learn
    }

    /// Opens Modules on one module's card, with its settings while it's on unless `showingSettings` is false.
    func openModule(_ moduleID: String, showingSettings: Bool = true) {
        focusedModule = moduleID
        showsCalendarEventForm = false
        focusShowsSettings = showingSettings
        moduleFocusRequest &+= 1
        section = .modules
    }

    /// Whether Calendar's Add event sheet is open.
    var showsCalendarEventForm = false

    /// Opens Modules on Calendar's card with the Add event sheet over it.
    func openCalendarEvent() {
        openModule("calendar", showingSettings: false)
        showsCalendarEventForm = true
    }

    /// Points at a row, or at none (`nil`) so a row picked earlier that never showed can't light up later.
    func point(at row: String?) {
        target = row
        targetClaimed = row == nil
        targetExpiresAt = .now + targetLifetime
        targetRequest &+= 1
    }

    /// True once per pick, for the row it points at, so it lights up when it first shows and not on every
    /// later visit to the page.
    func claim(_ row: String) -> Bool {
        guard row == target, !targetClaimed, ContinuousClock.now <= targetExpiresAt else { return false }
        targetClaimed = true
        return true
    }
}

/// Everything the app window's pages share: the settings, the real modules' data and the statistics.
/// Made once by the app; the window's views come and go around it.
@MainActor
final class AppContext {
    let preferences: Preferences
    let shortcuts: ShortcutController
    let stats: UsageStats
    let progress: LearnProgress
    /// Module ranking, favorites, ear sides and how the open notch moves between modules.
    let arrangement: ModuleArrangement
    /// Home's widgets and options, shared with the real notch (ADR-0042).
    let home: HomeSettings
    let shelfSettings: ShelfSettings
    let shelfStore: ShelfStore
    /// Recent copies shared with the real Shelf, so the Home gallery can offer Clipboard only when history has it.
    let shelfClipboard: ShelfClipboard?
    /// Where new screenshots are caught from, for Shelf settings. Nil in snapshots.
    let screenshots: ShelfScreenshots?
    let nowPlayingSettings: NowPlayingSettings
    /// What's playing, shared with the real notch (one helper process).
    let nowPlaying: NowPlayingCenter
    let statsStore: StatsStore
    /// Sparkle's update checks (released builds only).
    let updates: Updates
    /// Agents and AI Usage options, and their data shared with the real notch.
    let agentsSettings: AgentsSettings
    let agents: AgentsCenter
    let usage: UsageCenter
    /// Connect and Disconnect for the tools' hooks.
    let connector: AgentConnector
    /// The reminder to connect Devin (issue #78), shared with the real notch.
    let connectReminder: ConnectReminder
    /// The Timer's options, and its timer and stopwatch shared with the real notch.
    let timerSettings: TimerSettings
    let timers: TimerCenter
    /// Keep Awake's options, and its state shared with the real notch and the menu bar.
    let keepAwakeSettings: KeepAwakeSettings
    let keepAwake: KeepAwakeCenter
    let notesSettings: NotesSettings
    let notesStore: NotesStore
    let calendarSettings: CalendarSettings
    let calendar: CalendarCenter
    /// GitHub's options, and its pull requests and issues shared with the real notch.
    let githubSettings: GitHubSettings
    let github: GitHubCenter
    let navigation: AppNavigation
    /// Whether the real notch's bar has room for another favorite (ADR-0045). `nil` (snapshots, a notch not
    /// made yet) never refuses.
    var canAddFavorite: (@MainActor () -> Bool)?
    /// The real notch's favorites that have no tab for lack of room (Help says where they are).
    var favoritesWithoutTab: (@MainActor () -> [String])?
    /// Copies of the notch's modules on the real data, for Home's live notch.
    let makeLiveModules: () -> [any NotchModule]
    /// Which AI tools are on this Mac, for the offer to switch on Agents and AI Usage.
    let detectTools: () -> [AgentTool]

    init(
        preferences: Preferences,
        shortcuts: ShortcutController,
        stats: UsageStats,
        progress: LearnProgress,
        arrangement: ModuleArrangement,
        home: HomeSettings,
        shelfSettings: ShelfSettings,
        shelfStore: ShelfStore,
        shelfClipboard: ShelfClipboard? = nil,
        nowPlayingSettings: NowPlayingSettings,
        nowPlaying: NowPlayingCenter,
        statsStore: StatsStore,
        updates: Updates,
        agentsSettings: AgentsSettings,
        agents: AgentsCenter,
        usage: UsageCenter,
        connector: AgentConnector,
        connectReminder: ConnectReminder? = nil,
        timerSettings: TimerSettings,
        timers: TimerCenter,
        keepAwakeSettings: KeepAwakeSettings,
        keepAwake: KeepAwakeCenter,
        notesSettings: NotesSettings,
        notesStore: NotesStore,
        calendarSettings: CalendarSettings,
        calendar: CalendarCenter = CalendarCenter(),
        githubSettings: GitHubSettings,
        github: GitHubCenter,
        makeLiveModules: @escaping () -> [any NotchModule],
        detectTools: @escaping () -> [AgentTool] = { AgentsDetection.foundTools() },
        screenshots: ShelfScreenshots? = nil
    ) {
        self.screenshots = screenshots
        self.preferences = preferences
        navigation = AppNavigation(defaults: preferences.defaults)
        self.shortcuts = shortcuts
        self.stats = stats
        self.progress = progress
        self.arrangement = arrangement
        self.home = home
        self.shelfSettings = shelfSettings
        self.shelfStore = shelfStore
        self.shelfClipboard = shelfClipboard
        self.nowPlayingSettings = nowPlayingSettings
        self.nowPlaying = nowPlaying
        self.statsStore = statsStore
        self.updates = updates
        self.agentsSettings = agentsSettings
        self.agents = agents
        self.usage = usage
        self.connector = connector
        self.connectReminder = connectReminder ?? .preview(nil, settings: agentsSettings)
        self.timerSettings = timerSettings
        self.timers = timers
        self.keepAwakeSettings = keepAwakeSettings
        self.keepAwake = keepAwake
        self.notesSettings = notesSettings
        self.notesStore = notesStore
        self.calendarSettings = calendarSettings
        self.calendar = calendar
        self.githubSettings = githubSettings
        self.github = github
        self.makeLiveModules = makeLiveModules
        self.detectTools = detectTools
    }

    /// Whether the Clipboard widget can be offered: history is watching, or pinned copies still exist.
    var offersClipboardWidget: Bool {
        guard let shelfClipboard else { return shelfSettings.remembersCopies }
        return shelfClipboard.hasHistoryOrPins
    }

    /// Whether a module is switched on (its card's switch on the Modules page).
    func isEnabled(_ moduleID: String) -> Bool {
        switch moduleID {
        case "nowPlaying": nowPlayingSettings.isEnabled
        case "shelf": shelfSettings.isEnabled
        case "agents": agentsSettings.agentsEnabled
        case "aiUsage": agentsSettings.usageEnabled
        case "timer": timerSettings.isEnabled
        case "keepAwake": keepAwakeSettings.isEnabled
        case "notes": notesSettings.isEnabled
        case "calendar": calendarSettings.isEnabled
        case "github": githubSettings.isEnabled
        default: false
        }
    }

    func setEnabled(_ moduleID: String, _ enabled: Bool) {
        switch moduleID {
        case "nowPlaying": nowPlayingSettings.isEnabled = enabled
        case "shelf": shelfSettings.isEnabled = enabled
        case "agents": agentsSettings.agentsEnabled = enabled
        case "aiUsage": agentsSettings.usageEnabled = enabled
        case "timer": timerSettings.isEnabled = enabled
        case "keepAwake": keepAwakeSettings.isEnabled = enabled
        case "notes": notesSettings.isEnabled = enabled
        case "calendar": calendarSettings.isEnabled = enabled
        case "github": githubSettings.isEnabled = enabled
        default: break
        }
    }

    /// The modules' names and symbols for the app window, by ID.
    static func moduleInfo(_ moduleID: String) -> (title: String, symbol: String) {
        let info = ModuleCatalog.info(moduleID)
        return (info.title, info.symbol)
    }
}
