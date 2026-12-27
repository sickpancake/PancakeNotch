import AgentsCore
import AppKit
import CalendarCore
import GitHubCore
import ModuleCalendar
import ModuleGitHub
import KeepAwakeCore
import NotesCore
import Learn
import ModuleAgents
import ModuleKeepAwake
import ModuleNotes
import ModuleNowPlaying
import ModuleShelf
import NotchCore
import NowPlayingCore
import os
import Stats
import TimerCore
import ModuleTimer

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "io.github.sickpancake.PancakeNotch", category: "app")

    /// Set `PANCAKENOTCH_SIMULATE_NOTCH=1` to keep the old fixed-size virtual notch in testing.
    private let simulateNotch = ProcessInfo.processInfo.environment["PANCAKENOTCH_SIMULATE_NOTCH"] == "1"

    /// Module ranking, favorites, ear sides and navigation, shared by the notch and the app window.
    private let arrangement = ModuleArrangement(defaults: .standard)
    /// Home's widgets and options, shared by the notch and the editor in the app window (ADR-0042).
    private let home = HomeSettings(defaults: .standard)

    /// Set `PANCAKENOTCH_DEBUG_STATE=compact|expanded` to pin the notch in that state (screenshots, design work).
    private lazy var notchController = NotchWindowController(
        initialState: ProcessInfo.processInfo.environment["PANCAKENOTCH_DEBUG_STATE"].flatMap(NotchState.init(rawValue:)),
        arrangement: arrangement,
        home: home
    )

    private let preferences = Preferences()
    private let stats = UsageStats()
    private let shelfSettings = ShelfSettings()
    /// Loads only the saved item list; files are checked when the notch opens.
    private lazy var shelfStore = ShelfStore()
    private lazy var shelfClipboard: ShelfClipboard = {
        let clipboard = ShelfClipboard()
        clipboard.follow(shelfSettings)
        return clipboard
    }()
    /// Exists only while the Shelf is switched on.
    private var shelf: ShelfModule?
    /// Catches new screenshots onto the Shelf: watches only while its setting and the Shelf are on.
    private lazy var screenshots = ShelfScreenshots(settings: shelfSettings)
    private let nowPlayingSettings = NowPlayingSettings()
    /// What's playing. Its helper process runs only while Now Playing is switched on.
    /// `PANCAKENOTCH_DEBUG_PLAYER=practice` plays the silent practice songs instead (benchmark: CI has
    /// no music), without recording them in the statistics.
    private lazy var nowPlaying: NowPlayingCenter = {
        if ProcessInfo.processInfo.environment["PANCAKENOTCH_DEBUG_PLAYER"] == "practice" { return .practice() }
        let center = NowPlayingCenter.live(settings: nowPlayingSettings)
        center.onListened = { [weak self] record in
            // Music taste and videos are counted apart: YouTube in Chrome isn't a song.
            let kind = PlayKind.of(app: record.bundleID, album: record.album,
                                   mediaType: record.mediaType, artworkAspect: record.artworkAspect)
            self?.statistics.recordListening(
                title: record.title, artist: record.artist, album: record.album,
                bundleID: record.bundleID, kind: kind, started: record.started, seconds: record.seconds
            )
        }
        return center
    }()
    /// Exists only while Now Playing is switched on.
    private var nowPlayingModule: NowPlayingModule?
    /// Listening, usage and app-health statistics, in a local file (ADR-0018).
    private let statistics = StatsStore(url: StatsStore.defaultURL())
    private let agentsSettings = AgentsSettings()
    /// Agent threads. Follows the tools only while Agents is switched on.
    private lazy var agents = AgentsCenter(settings: agentsSettings)
    /// AI accounts, limits and token history. Follows them only while AI Usage is switched on.
    private lazy var usage = UsageCenter(settings: agentsSettings, stats: statistics)
    /// Reads the tools' hook files when first asked (Agents switched on, or its settings shown).
    private lazy var connector: AgentConnector = {
        let connector = AgentConnector(settings: agentsSettings)
        connector.devinCloud = devinCloud
        connector.cloudAgents = cloudAgents
        return connector
    }()
    /// Reminds the user to connect Devin when it's on this Mac but not connected (issue #78): a strip under
    /// the notch once, a row in Agents and a card on Home and Modules. Reads the hook files only once
    /// Devin is found.
    private lazy var connectReminder = ConnectReminder(settings: agentsSettings) { [unowned self] in self.connector }
    /// Devin's cloud sessions, after the user connects a token. Asks Devin only while Agents or AI Usage is on.
    private let devinCloud = DevinCloud()
    /// Grok Build's cloud agents and GitHub's coding agent, once turned on. Asks only while Agents is on.
    private let cloudAgents = CloudAgents()
    /// Exists only while Agents is switched on.
    private var agentsModule: AgentsModule?
    /// Exists only while AI Usage is switched on.
    private var usageModule: AIUsageModule?
    private let timerSettings = TimerSettings()
    /// The timer and stopwatch, saved between launches. Follows wake and clock changes only while the
    /// Timer is switched on.
    private lazy var timers = TimerCenter(defaults: .standard)
    /// Exists only while the Timer is switched on.
    private var timerModule: TimerModule?
    private let keepAwakeSettings = KeepAwakeSettings()
    /// Keeps the Mac awake (ADR-0041): a session you started survives a relaunch as the Reopen setting says.
    /// Follows the battery, wakes and clock changes only while Keep Awake is switched on.
    private lazy var keepAwake = KeepAwakeCenter(
        settings: keepAwakeSettings, defaults: .standard, holder: PowerAssertion(), power: Self.readPower
    )
    /// The battery: IOKit's, or in testing builds `PANCAKENOTCH_FAKE_BATTERY`'s pretend one (FakeBattery.swift).
    private static var readPower: () -> PowerState {
        #if PANCAKENOTCH_INTERNAL_TESTING
        if let path = FakeBattery.path { return { FakeBattery.read(path) } }
        #endif
        return PowerState.current
    }
    /// Exists only while Keep Awake is switched on.
    private var keepAwakeModule: KeepAwakeModule?
    private let notesSettings = NotesSettings()
    private let calendarSettings = CalendarSettings()
    /// The live agenda shared by Calendar, Home and the module settings.
    private let calendar = CalendarCenter()
    /// Exists only while Calendar is switched on.
    private var calendarModule: CalendarModule?
    private let githubSettings = GitHubSettings()
    /// GitHub pull requests and issues, read through the GitHub CLI only while GitHub is switched on.
    private lazy var github = GitHubCenter(settings: githubSettings)
    /// Exists only while GitHub is switched on.
    private var githubModule: GitHubModule?
    private var loadedNotesStore: NotesStore?
    /// Load once when Notes or the app window first needs it.
    private var notesStore: NotesStore {
        if let loadedNotesStore { return loadedNotesStore }
        let store = NotesStore(loadAsynchronously: true)
        loadedNotesStore = store
        return store
    }
    /// Exists only while Notes is switched on.
    private var notesModule: NotesModule?
    /// The Shelf in Home's live notch, which can convert a file too. Kept after Home closes, so a
    /// conversion started there finishes and keeps the Mac awake while it runs.
    private var liveShelf: ShelfModule?
    /// Each `observeWork` chain, so only the newest one carries on.
    private var workGeneration = 0
    private var followedAccountFolders: [String] = []
    /// Keeps at most one app-health sample per 10 minutes, taken when the notch or window opens.
    private var healthSampler = HealthSampler()
    private var lastStatisticsCleanup: Date?
    /// The Shelf's item count, to count items put on it.
    private var shelfCount: Int?
    private lazy var shortcuts = ShortcutController(
        activeModules: Set(notchController.modules.map(\.moduleID)),
        action: { [weak self] in self?.notchController.toggle() },
        moduleAction: { [weak self] moduleID in self?.notchController.toggle(moduleID: moduleID) }
    )
    /// Finished lessons and whether the welcome has been seen.
    private let learnProgress = LearnProgress()
    /// Sparkle's daily update check (released builds only).
    private let updates = Updates()
    private lazy var appWindow: AppWindowController = {
        let context = AppContext(
            preferences: preferences,
            shortcuts: shortcuts,
            stats: stats,
            progress: learnProgress,
            arrangement: arrangement,
            home: home,
            shelfSettings: shelfSettings,
            shelfStore: shelfStore,
            shelfClipboard: shelfClipboard,
            nowPlayingSettings: nowPlayingSettings,
            nowPlaying: nowPlaying,
            statsStore: statistics,
            updates: updates,
            agentsSettings: agentsSettings,
            agents: agents,
            usage: usage,
            connector: connector,
            connectReminder: connectReminder,
            timerSettings: timerSettings,
            timers: timers,
            keepAwakeSettings: keepAwakeSettings,
            keepAwake: keepAwake,
            notesSettings: notesSettings,
            notesStore: notesStore,
            calendarSettings: calendarSettings,
            calendar: calendar,
            githubSettings: githubSettings,
            github: github,
            makeLiveModules: { [weak self] in self?.makeLiveModules() ?? [] },
            screenshots: screenshots
        )
        // The Modules page's stars refuse a favorite the real notch's bar has no room for (ADR-0045).
        context.canAddFavorite = { [weak self] in self?.notchController.model?.canAddFavorite ?? true }
        context.favoritesWithoutTab = { [weak self] in self?.notchController.model?.favoritesWithoutTab ?? [] }
        let controller = AppWindowController(context: context)
        controller.onShow = { [weak self] in
            self?.sampleHealth()
            self?.connectReminder.check()
        }
        return controller
    }()
    private lazy var menuBar = MenuBarController(
        preferences: preferences,
        updates: updates,
        keepAwake: keepAwake,
        openApp: { [weak self] in self?.showAppWindow() },
        openSettings: { [weak self] in self?.showSettings() }
    )

    private var screenObserver: NSObjectProtocol?
    private var menuBarObserver: NSObjectProtocol?
    private var menuBarAutoHideObserver: NSKeyValueObservation?
    private var spaceObserver: NSObjectProtocol?
    private var appObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    /// Hides the notch in full screen as the user chose.
    private lazy var fullScreen = FullScreenWatch(
        preferences: preferences,
        nowPlaying: nowPlaying,
        notch: notchController,
        screen: { NSScreen.notchScreen }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Writing to a helper that already quit (Codex's limits request) is an error, not a reason to quit.
        signal(SIGPIPE, SIG_IGN)
        // Off-screen pictures, in testing builds only (Package.swift).
        #if PANCAKENOTCH_INTERNAL_TESTING
        if let path = ProcessInfo.processInfo.environment["PANCAKENOTCH_SNAPSHOT"] {
            writeSnapshot(to: path)
            return
        }
        if let path = ProcessInfo.processInfo.environment["PANCAKENOTCH_SNAPSHOT_SETTINGS"] {
            try? AppWindowController.writeSnapshots(to: URL(fileURLWithPath: path))
            NSApp.terminate(nil)
            return
        }
        if FakeBattery.path != nil { FakeBattery.watch { [weak self] in self?.keepAwake.powerChanged() } }
        #endif
        NSApp.mainMenu = MainMenu.make(target: self, settingsAction: #selector(showSettings), searchAction: #selector(toggleSearch),
                                       updatesAction: updates.isAvailable ? #selector(checkForUpdates) : nil)
        notchController.onOpen = { [weak self] in
            guard let self else { return }
            self.stats.recordOpen()
            self.statistics.recordNotchOpen()
            self.sampleHealth()
            self.removeOldStatisticsDaily()
        }
        notchController.onModuleShown = { [weak self] moduleID in self?.statistics.recordModuleShown(moduleID) }
        notchController.openSettings = { [weak self] in self?.showSettings() }
        notchController.openAppPage = { [weak self] page in
            switch page {
            case .homeEditor: self?.appWindow.show(section: .home)
            case .modules: self?.appWindow.show(section: .modules)
            case .statistics: self?.appWindow.show(section: .statistics)
            case .module(let moduleID): self?.appWindow.show(module: moduleID)
            case .addCalendarEvent: self?.appWindow.addCalendarEvent()
            }
        }
        notchController.homeExtras = HomeExtras.live(statistics: statistics, home: home, readPower: Self.readPower)
        observePreferences()
        seedShelfIfRequested()
        observeModules()
        cycleNotchIfRequested()
        _ = shortcuts // registers the saved shortcut
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateGeometry() }
        }
        // `_HIHideMenuBar` is the setting itself, unlike the racy `visibleFrame` height. Watch it
        // both ways macOS exposes the change: either one can refresh geometry with the new value.
        menuBarAutoHideObserver = UserDefaults.standard.observe(\.menuBarAutoHides) { [weak self] _, _ in
            Task { @MainActor in self?.updateGeometry() }
        }
        menuBarObserver = DistributedNotificationCenter.default.addObserver(
            forName: Notification.Name("AppleInterfaceMenuBarHidingChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateGeometry() }
        }
        // Entering or leaving a full-screen app switches Spaces. macOS hides the notch during the swipe,
        // so a pointer that left meanwhile sent no hover exit: check it now.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.fullScreen.update()
                self?.notchController.model?.pointerMayHaveLeft()
            }
        }
        // Switching apps can bring a listed app to the front within the same Space.
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.fullScreen.update() }
        }
        updateGeometry()
        // Devin installed since last time, or never connected: looked for once the notch has settled, then
        // whenever PancakeNotch comes forward. In between, only its folders are watched (ConnectReminder).
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.connectReminder.check() }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.connectReminder.check()
        }
        updates.onPendingChange = { [weak self] in self?.menuBar.updateIcon() }
        updates.start()
        showWelcomeIfNeeded()
        // Housekeeping waits until the notch has drawn. Old statistics go on the first open of the day
        // (removeOldStatisticsDaily), so the statistics file isn't opened at launch.
        DispatchQueue.main.async { [shelfStore] in
            ShelfModule.removeTemporaryFiles()
            PracticeShelf.removeLeftovers()
            shelfStore.removeOrphanedFiles()
        }
    }

    /// The first launch (or the first since the welcome was added) opens the window on the welcome.
    /// Only once: a welcome paused by closing the window waits until the window is opened again.
    /// `PANCAKENOTCH_SKIP_ONBOARDING=1` keeps it closed, e.g. for the idle memory check.
    private func showWelcomeIfNeeded() {
        guard !learnProgress.onboardingDone, !learnProgress.onboardingShown,
              ProcessInfo.processInfo.environment["PANCAKENOTCH_SKIP_ONBOARDING"] == nil else { return }
        showAppWindow()
    }

    /// Saves any pending editor changes and stops background work.
    func applicationWillTerminate(_ notification: Notification) {
        shelfStore.saveEdits()
        // Ends the Now Playing helper and the current listening stretch, then lets it reach the file.
        if nowPlayingModule != nil { nowPlaying.stop() }
        agents.stop()
        usage.stop()
        if timerModule != nil { timers.stop() }
        // macOS drops the power hold with the process anyway; this makes it immediate.
        if keepAwakeModule != nil { keepAwake.stop() }
        if githubModule != nil { github.stop() }
        loadedNotesStore?.waitForWrites()
        statistics.waitForWrites()
    }

    /// Opening the app again (Finder, Spotlight, Launchpad) shows the app window — the way back
    /// when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showAppWindow()
        return false
    }

    @objc private func showAppWindow() {
        appWindow.show()
    }

    /// Settings… (⌘, or the menu bar) and the notch's gear: the window on General.
    @objc private func showSettings() {
        appWindow.show(section: .general)
    }

    /// ⌘K: the search over the window. The menu bar only shows while the window is open.
    @objc private func toggleSearch() {
        appWindow.toggleSearch()
    }

    @objc private func checkForUpdates() {
        updates.checkNow()
    }

    /// Applies preferences now and again whenever one changes (no polling). Only the preferences are
    /// read while tracking: applying them touches the notch, whose changes mustn't re-run this.
    private func observePreferences() {
        let (enabled, behavior, menuBarIcon, virtualVisibility, _) = withObservationTracking {
            (preferences.notchEnabled, preferences.notchBehavior, preferences.showMenuBarIcon,
             preferences.virtualNotchVisibility, preferences.fullScreenHiding)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observePreferences() }
        }
        notchController.isEnabled = enabled
        notchController.behavior = behavior
        notchController.virtualVisibility = virtualVisibility
        menuBar.isVisible = menuBarIcon
        fullScreen.update()
    }

    /// `PANCAKENOTCH_SHELF_SEED=/folder` fills an empty Shelf with that folder's files (memory checks;
    /// pair it with `PANCAKENOTCH_SHELF_DIR` so the real Shelf isn't touched).
    private func seedShelfIfRequested() {
        #if PANCAKENOTCH_INTERNAL_TESTING
        let seed = ProcessInfo.processInfo.environment["PANCAKENOTCH_SHELF_SEED"]
        #else
        let seed: String? = nil
        #endif
        guard let path = seed, shelfStore.items.isEmpty,
              let files = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)
        else { return }
        let inputs = files.sorted { $0.path < $1.path }.map { ShelfInput.file($0, owned: false) }
        shelfStore.add(inputs, duplicates: .addAgain)
    }

    /// `PANCAKENOTCH_DEBUG_CYCLE=<seconds>` opens and closes the notch on that beat (benchmark: what the
    /// animations cost). A debug switch only: normal use has no such loop (AGENTS.md rule 2).
    private func cycleNotchIfRequested() {
        guard let value = ProcessInfo.processInfo.environment["PANCAKENOTCH_DEBUG_CYCLE"],
              let seconds = Double(value), seconds > 0 else { return }
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(seconds))
                guard let self else { return }
                guard let model = notchController.model else { continue }
                if model.state == .expanded { model.close() } else { model.open() }
            }
        }
    }

    /// A second copy of what the real notch shows, on the same real data, for the live notch on Overview.
    /// Each copy has its own open/selected state; items, the song and settings are shared.
    private func makeLiveModules() -> [any NotchModule] {
        var modules: [any NotchModule] = []
        if nowPlayingSettings.isEnabled { modules.append(NowPlayingModule(center: nowPlaying)) }
        liveShelf = shelfSettings.isEnabled ? ShelfModule(store: shelfStore, settings: shelfSettings, clipboard: shelfClipboard) : nil
        liveShelf?.takesNotes = { [weak self] inputs in self?.takeNotes(inputs) ?? inputs }
        if let liveShelf { modules.append(liveShelf) }
        if agentsSettings.agentsEnabled { modules.append(AgentsModule(center: agents, peeks: false, reminder: connectReminder)) }
        if agentsSettings.usageEnabled { modules.append(AIUsageModule(center: usage, peeks: false)) }
        if timerSettings.isEnabled { modules.append(TimerModule(center: timers, settings: timerSettings, presents: false)) }
        if keepAwakeSettings.isEnabled { modules.append(KeepAwakeModule(center: keepAwake, presents: false)) }
        if notesSettings.isEnabled {
            let notes = NotesModule(store: notesStore, settings: notesSettings)
            if shelfSettings.isEnabled { notes.sendsToShelf = sendNoteToShelf }
            modules.append(notes)
        }
        if calendarSettings.isEnabled { modules.append(CalendarModule(center: calendar, presents: false)) }
        if githubSettings.isEnabled { modules.append(GitHubModule(center: github, peeks: false)) }
        observeWork()
        return modules
    }

    /// Creates each module while it's switched on and drops it when it's off (Now Playing's helper
    /// stops; the Shelf takes no drops). Runs again whenever a switch changes (no polling).
    private func observeModules() {
        let (nowPlayingOn, shelfOn, agentsOn, usageOn, accountFolders, timerOn, keepAwakeOn, notesOn, calendarOn, githubOn) = withObservationTracking {
            (nowPlayingSettings.isEnabled, shelfSettings.isEnabled, agentsSettings.agentsEnabled,
             agentsSettings.usageEnabled, agentsSettings.addedFolders, timerSettings.isEnabled, keepAwakeSettings.isEnabled,
             notesSettings.isEnabled, calendarSettings.isEnabled, githubSettings.isEnabled)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeModules() }
        }
        // Work that stops because its module went off starts no 2-minute tail (Keep Awake).
        let hadWorkModules = (agentsModule != nil, shelf != nil || liveShelf != nil)
        let accountsChanged = accountFolders != followedAccountFolders
        followedAccountFolders = accountFolders
        if nowPlayingOn {
            if nowPlayingModule == nil { nowPlayingModule = NowPlayingModule(center: nowPlaying) }
            nowPlaying.start()
        } else if nowPlayingModule != nil {
            nowPlayingModule = nil
            nowPlaying.stop()
        }
        if shelfOn {
            if shelf == nil {
                let module = ShelfModule(store: shelfStore, settings: shelfSettings, clipboard: shelfClipboard)
                shelfCount = shelfStore.items.count
                module.onEvent = { [weak self] event in self?.shelfChanged(event) }
                module.takesNotes = { [weak self] inputs in self?.takeNotes(inputs) ?? inputs }
                shelf = module
            }
        } else {
            shelf = nil
            liveShelf = nil
        }
        screenshots.follow(shelf)
        if agentsOn {
            if agentsModule == nil {
                agentsModule = AgentsModule(center: agents, reminder: connectReminder)
                agentsModule?.openAccounts = { [weak self] in self?.appWindow.show(module: "agents") }
                agents.start()
                connector.updateHelperIfConnected()
            } else if accountsChanged {
                agents.refreshAccounts()
            }
        } else if agentsModule != nil {
            agentsModule = nil
            agents.stop()
        }
        if usageOn {
            if usageModule == nil {
                usageModule = AIUsageModule(center: usage)
                usage.start()
            } else if accountsChanged {
                usage.refreshAccounts()
            }
        } else if usageModule != nil {
            usageModule = nil
            usage.stop()
        }
        if timerOn {
            if timerModule == nil {
                timerModule = TimerModule(center: timers, settings: timerSettings)
                timers.start()
                // Wakes and clock changes missed while it was off.
                timers.timeMayHaveJumped()
            }
        } else if timerModule != nil {
            timerModule = nil
            // Switched off, nothing could ring or show Done: a timer stops with it rather than end in
            // silence. The stopwatch can't ring, so it keeps its time for when the Timer comes back.
            timers.cancelTimer()
            timers.stopTimer()
            timers.stop()
        }
        if keepAwakeOn {
            if keepAwakeModule == nil {
                keepAwakeModule = KeepAwakeModule(center: keepAwake)
                // The battery now, and a session that ran out while it was off.
                keepAwake.start()
            }
        } else if keepAwakeModule != nil {
            // The center lets the Mac go by itself when its switch goes off; this stops its listeners.
            keepAwakeModule = nil
            keepAwake.stop()
        }
        if notesOn {
            if notesModule == nil { notesModule = NotesModule(store: notesStore, settings: notesSettings) }
            // Send to Shelf shows only while the Shelf is on.
            if let notesModule, (notesModule.sendsToShelf != nil) != shelfOn {
                notesModule.sendsToShelf = shelfOn ? sendNoteToShelf : nil
            }
        } else {
            notesModule = nil
        }
        if calendarOn {
            if calendarModule == nil {
                calendar.start(settings: calendarSettings)
                calendarModule = CalendarModule(center: calendar, settings: calendarSettings)
            }
        } else if calendarModule != nil {
            calendarModule = nil
            calendar.stop()
        }
        if githubOn {
            if githubModule == nil {
                github.start()
                githubModule = GitHubModule(center: github)
            }
        } else if githubModule != nil {
            githubModule = nil
            github.stop()
        }
        devinCloud.follow(agents: agentsModule == nil ? nil : agents, usage: usageModule == nil ? nil : usage)
        cloudAgents.follow(agents: agentsModule == nil ? nil : agents)
        notchController.modules = [nowPlayingModule as (any NotchModule)?, shelf, agentsModule, usageModule, timerModule, keepAwakeModule,
                                   notesModule, calendarModule, githubModule]
            .compactMap { $0 }
        shortcuts.setActiveModules(Set(notchController.modules.map(\.moduleID)))
        observeWork(startsTail: !(hadWorkModules.0 && agentsModule == nil) && !(hadWorkModules.1 && shelf == nil))
        menuBar.updateIcon()
    }

    /// A note's Send to Shelf (issue #146). Checks the Shelf is still on: Home's live notch keeps its
    /// Notes until it's made again.
    private var sendNoteToShelf: @MainActor (String, String) -> NotesShelfResult {
        { [weak self] fileName, text in
            guard let self, self.shelfSettings.isEnabled else { return .failed }
            return NotesShelf.send(fileName: fileName, text: text, to: self.shelfStore)
        }
    }

    /// Text dropped on the Shelf that Notes' settings turn into notes.
    private func takeNotes(_ inputs: [ShelfInput]) -> [ShelfInput] {
        ShelfNotes.take(inputs, into: notesStore, settings: notesSettings)
    }

    /// Tells Keep Awake when an agent works (or waits for you) and when the Shelf converts a file, and puts
    /// the cup on the menu bar icon while it keeps the Mac awake. Runs again on each change (no polling);
    /// the modules being switched on or off start a new chain from `observeModules`.
    private func observeWork(startsTail: Bool = true) {
        workGeneration += 1
        let generation = workGeneration
        let (agentsBusy, converting, _) = withObservationTracking {
            (agentsModule != nil && agents.isBusy, shelf?.isConverting == true || liveShelf?.isConverting == true,
             keepAwake.isHolding)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.workGeneration == generation else { return }
                self.observeWork()
            }
        }
        keepAwake.setWork(agents: agentsBusy, converting: converting, startsTail: startsTail)
        menuBar.updateIcon()
    }

    /// Counts items put on the Shelf and sent with AirDrop, for the statistics.
    private func shelfChanged(_ event: ShelfEvent) {
        switch event {
        case .itemsChanged(let count):
            if let before = shelfCount, count > before { statistics.recordShelved(count: count - before) }
            shelfCount = count
        case .airDropped(let count):
            statistics.recordAirDropped(count: count)
        default:
            break
        }
    }

    /// Statistics older than 90 days go on the first notch open of each day (the app can run for
    /// weeks), never on a timer.
    private func removeOldStatisticsDaily() {
        let today = Calendar.current.startOfDay(for: Date())
        guard lastStatisticsCleanup != today else { return }
        lastStatisticsCleanup = today
        statistics.removeOld()
    }

    /// An app-health sample (memory and CPU, the Now Playing helper included), at most every 10 minutes.
    private func sampleHealth() {
        let helper = nowPlayingModule != nil ? nowPlaying.helperProcessID : nil
        if let sample = healthSampler.sample(now: Date(), helperPID: helper) {
            statistics.recordHealth(sample)
        }
    }

    private func updateGeometry() {
        let geometry = currentGeometry()
        if let geometry {
            logger.info("Notch at \(String(describing: geometry.notchRect), privacy: .public) simulated=\(geometry.isSimulated) menuBarAutoHides=\(geometry.menuBarAutoHides)")
        } else {
            logger.info("No notch available; idling")
        }
        notchController.update(geometry: geometry)
        fullScreen.update()
    }

    /// Renders all notch states to a PNG and quits. See `NotchSnapshot`.
    private func writeSnapshot(to path: String) {
        let geometry = currentGeometry() ?? .simulated(in: NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 982))
        do {
            try NotchSnapshot.write(geometry: geometry, to: URL(fileURLWithPath: path), moduleRows: { layout in
                var rows = NowPlayingSnapshot.models(layout: layout)
                rows += Self.moduleSnapshots(layout: layout)
                rows += ShelfSnapshot.models(layout: layout)
                rows += AgentsSnapshot.models(layout: layout)
                rows += TimerSnapshot.models(layout: layout) { NowPlayingSnapshot.module() }
                rows += KeepAwakeSnapshot.models(layout: layout, others: { [NowPlayingSnapshot.module()] }, withTimer: {
                        [NowPlayingSnapshot.module(), TimerSnapshot.module { center, clock in
                            center.startTimer(seconds: 25 * 60)
                            clock.advance(4 * 60 + 18)
                        }]
                    })
                rows += NotesSnapshot.models(layout: layout) { [NowPlayingSnapshot.module()] }
                return rows
            })
            // Home on its own sheet beside it ("notch-home.png"), so the main sheet stays sharp.
            let url = URL(fileURLWithPath: path)
            let homeURL = URL(fileURLWithPath: url.deletingPathExtension().path + "-home.png")
            try NotchSnapshot.write(geometry: geometry, to: homeURL, includesStates: false,
                                    additionalRows: { HomeSnapshot.pickerRows(layout: $0) },
                                    moduleRows: { HomeSnapshot.models(layout: $0) })
            // Calendar on its own sheet ("notch-calendar.png"): the main one is as tall as a picture gets.
            let calendarURL = URL(fileURLWithPath: url.deletingPathExtension().path + "-calendar.png")
            try NotchSnapshot.write(geometry: geometry, to: calendarURL, includesStates: false,
                                    moduleRows: { CalendarSnapshot.models(layout: $0) { [NowPlayingSnapshot.module()] } })
            // GitHub on its own sheet too ("notch-github.png").
            let githubURL = URL(fileURLWithPath: url.deletingPathExtension().path + "-github.png")
            try NotchSnapshot.write(geometry: geometry, to: githubURL, includesStates: false,
                                    moduleRows: { GitHubSnapshot.models(layout: $0) { [NowPlayingSnapshot.module()] } })
            // The Library on its own sheet too ("notch-library.png", ADR-0045).
            let libraryURL = URL(fileURLWithPath: url.deletingPathExtension().path + "-library.png")
            try NotchSnapshot.write(geometry: geometry, to: libraryURL, includesStates: false,
                                    moduleRows: { LibrarySnapshot.models(layout: $0) + Self.barTipSnapshots(layout: $0) })
        } catch {
            logger.error("Snapshot failed: \(error.localizedDescription, privacy: .public)")
        }
        NSApp.terminate(nil)
    }

    /// The bar's tips, as if hovered: a tab's number key, Home's 0, the Library's swipe, no key past the ninth.
    private static func barTipSnapshots(layout: NotchLayout) -> [NotchViewModel] {
        func tip(_ id: String, order: [String]? = nil, navigation: NotchNavigation = .tabsAndMenu) -> NotchViewModel {
            let arrangement = ModuleArrangement()
            if let order { arrangement.order = order }
            arrangement.navigation = navigation
            let model = NotchViewModel(layout: layout, state: .expanded, arrangement: arrangement)
            model.modules = [NowPlayingSnapshot.module(), ShelfPreviewModule(), TimerSnapshot.module()]
            model.select("shelf")
            model.snapshotBarTip = id
            return model
        }
        let pastNine = (1...9).map { "removed\($0)" } + ["timer"] + ModuleArrangement.knownModules.filter { $0 != "timer" }
        return [tip("shelf"), tip(NotchViewModel.homeTip), tip(NotchViewModel.libraryTip), tip("timer", order: pastNine),
                tip(NotchViewModel.homeTip, navigation: .menu)]
    }

    /// Now Playing and the Shelf together: both ears, the tabs, Home, the Shelf picked, "Home only".
    private static func moduleSnapshots(layout: NotchLayout) -> [NotchViewModel] {
        func model(_ state: NotchState, navigation: NotchNavigation = .tabsAndMenu, swapped: Bool = false,
                   shelf: any NotchModule = ShelfPreviewModule(), setUp: (NotchViewModel) -> Void = { _ in }) -> NotchViewModel {
            let arrangement = ModuleArrangement()
            arrangement.navigation = navigation
            arrangement.swapsEarSides = swapped
            let model = NotchViewModel(layout: layout, state: state, arrangement: arrangement)
            model.modules = [NowPlayingSnapshot.module(), shelf]
            setUp(model)
            return model
        }
        // All six module tabs beside a real-width camera cutout, with Keep Awake selected.
        let allModules = NotchViewModel(layout: layout, state: .expanded, arrangement: ModuleArrangement())
        let agents = AgentsModule(center: .practice())
        agents.isSnapshot = true
        let usage = AIUsageModule(center: .practice())
        usage.isSnapshot = true
        allModules.modules = [NowPlayingSnapshot.module(), ShelfPreviewModule(), agents, usage,
                              TimerSnapshot.module(), KeepAwakeSnapshot.module { center, _ in center.turnOn(.timed(3600)) }]
        allModules.select("keepAwake")
        return [
            allModules,
            model(.compact, shelf: ShelfSnapshot.module(itemCount: 16)),
            model(.compact, swapped: true, shelf: ShelfSnapshot.module(itemCount: 20)),
            // Three active modules: the third doesn't fit, so a "+1" count sits inside the outer edge of an ear.
            model(.compact, shelf: ShelfSnapshot.module(itemCount: 17)) { $0.modules.append(KeepAwakeSnapshot.module { center, _ in center.turnOn(.timed(3600)) }) },
            // Hovering the "+n" count opens a small popover listing the displaced modules on the chip's side.
            model(.compact, shelf: ShelfSnapshot.module(itemCount: 17)) {
                $0.modules.append(KeepAwakeSnapshot.module { center, _ in center.turnOn(.timed(3600)) })
                $0.modules.append(TimerSnapshot.module { center, clock in
                    center.startTimer(seconds: 25 * 60)
                    clock.advance(4 * 60 + 18)
                })
                $0.showOverflowPopoverForSnapshot()
            },
            model(.compact, navigation: .tabs, swapped: true, shelf: ShelfSnapshot.module(itemCount: 17)) {
                $0.modules.append(KeepAwakeSnapshot.module { center, _ in center.turnOn(.timed(3600)) })
                $0.showOverflowPopoverForSnapshot()
            },
            model(.expanded),
            model(.expanded) { $0.toggleHome() },
            model(.expanded) { $0.select("shelf") },
            model(.expanded, navigation: .tabs) { $0.select("shelf") },
            model(.expanded, navigation: .menu),
        ]
    }

    private func currentGeometry() -> NotchGeometry? {
        guard let screen = NSScreen.notchScreen else { return nil }
        if let geometry = screen.notchGeometry { return geometry }
        if simulateNotch { return .simulated(in: screen.frame) }
        return screen.virtualNotchGeometry
    }
}

extension AppDelegate: NSMenuItemValidation {
    /// Dims Search… (⌘K) while it can't open, so the shortcut doesn't look like it does nothing.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleSearch) { return appWindow.canToggleSearch }
        return true
    }
}
