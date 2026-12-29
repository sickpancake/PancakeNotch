import Foundation
import Learn
import NotchCore

/// Everything the app window's search finds (ADR-0047): its pages, modules, every setting, the keyboard
/// shortcuts, the lessons and the Help topics. Settings and Help are listed here by hand, with the rows they
/// point at marked `.searchTarget(id)` in the page; AppSearchTests fail when the two drift apart.
@MainActor
enum AppSearchCatalog {
    /// In the order ties are shown: pages and modules before the settings inside them.
    static let items: [AppSearchItem] = pages + modules + statisticsSections + settings + moduleSettings + shortcuts + lessons + help

    static let ranking = makeRanking(items)

    /// The catalog for this screen: the virtual-notch row exists only where that setting does.
    static func items(hasPhysicalNotch: Bool) -> [AppSearchItem] {
        guard hasPhysicalNotch else { return items }
        return items.filter { $0.id != "notch.virtualNotch" }
    }

    static func makeRanking(_ items: [AppSearchItem]) -> SearchRanking {
        SearchRanking(
            documents: items.map { SearchDocument(id: $0.id, title: $0.title, aliases: $0.aliases, keywords: $0.keywords, context: [$0.place] + $0.details) },
            synonyms: synonyms,
            stopWords: words(String(localized: "how, do, does, can, i, me, my, the, a, an, to, of, for, is, it, where, what, want, change, set, setting, settings, option, options, preference, preferences, enable, disable, toggle, turn, make",
                                    comment: "Words the app window's search ignores in a question like “how do I change the shortcut”, separated by commas"))
        )
    }

    /// Words that mean the same thing to the search, one group per line.
    private static let synonyms: [[String]] = [
        String(localized: "shortcut, hotkey, keybinding, keys, keyboard", comment: "Search synonyms, separated by commas"),
        String(localized: "startup, login, launch, boot, autostart", comment: "Search synonyms, separated by commas"),
        String(localized: "music, song, audio, track, media", comment: "Search synonyms, separated by commas"),
        String(localized: "sleep, awake, caffeinate, caffeine, insomnia", comment: "Search synonyms, separated by commas"),
        String(localized: "delete, remove, clear, erase, empty, trash", comment: "Search synonyms, separated by commas"),
        String(localized: "notification, notify, alert, popup, peek, banner", comment: "Search synonyms, separated by commas"),
        String(localized: "hide, hidden, invisible, disappear", comment: "Search synonyms, separated by commas"),
        String(localized: "update, upgrade, version, sparkle", comment: "Search synonyms, separated by commas"),
        String(localized: "stats, statistics, analytics, numbers, history", comment: "Search synonyms, separated by commas"),
        String(localized: "help, support, troubleshoot, problem, fix, broken, bug", comment: "Search synonyms, separated by commas"),
        String(localized: "lesson, tutorial, guide, practice, course", comment: "Search synonyms, separated by commas"),
        String(localized: "hover, pointer, mouse, cursor", comment: "Search synonyms, separated by commas"),
        String(localized: "animation, motion, movement, springs", comment: "Search synonyms, separated by commas"),
        String(localized: "screenshot, screencapture, capture", comment: "Search synonyms, separated by commas"),
        String(localized: "haptic, vibration, vibrate, feedback", comment: "Search synonyms, separated by commas"),
        String(localized: "battery, power, charge, charging, charger", comment: "Search synonyms, separated by commas"),
        String(localized: "fullscreen, full", comment: "Search synonyms, separated by commas"),
    ].map(words)

    // MARK: Pages and modules

    private static var pages: [AppSearchItem] {
        AppSection.allCases.map { page in
            let number = (AppSection.allCases.firstIndex(of: page) ?? 0) + 1
            return AppSearchItem(id: "page.\(page.rawValue)", kind: .page, title: page.title, place: "", symbol: page.symbol,
                                 aliases: words(pageNames(page)), keywords: words(pageWords(page)), keys: number <= 9 ? "⌘\(number)" : nil,
                                 destination: .page(page))
        }
    }

    /// Statistics' sections, after the modules so "AI usage" finds the module first.
    private static var statisticsSections: [AppSearchItem] {
        [
            statistics("statistics.media", String(localized: "Media"),
                       String(localized: "listening, watching, music, videos, most played, top artists, plays, time listened", comment: "Search words")),
            statistics("statistics.usage", String(localized: "Usage"),
                       String(localized: "notch opens, files shelved, AirDropped, most-used modules", comment: "Search words")),
            statistics("statistics.aiUsage", String(localized: "AI usage"),
                       String(localized: "tokens, models, top models", comment: "Search words"), needs: "aiUsage"),
            statistics("statistics.health", String(localized: "App health"),
                       String(localized: "memory, CPU, performance, RAM, speed", comment: "Search words")),
        ]
    }

    /// Other names for a page, as strong as its title: the page is what they mean.
    private static func pageNames(_ page: AppSection) -> String {
        switch page {
        case .home: String(localized: "widgets, home editor", comment: "Other names for the Home page in the search, separated by commas")
        case .learn: String(localized: "lessons, tutorials", comment: "Other names for the Learn page in the search, separated by commas")
        case .keyboard: String(localized: "shortcuts, keyboard shortcuts, hotkeys", comment: "Other names for the Keyboard page in the search, separated by commas")
        default: ""
        }
    }

    /// Words for the page as a whole; words of one of its rows belong to that row, so the search lands on it.
    private static func pageWords(_ page: AppSection) -> String {
        switch page {
        case .overview: String(localized: "dashboard, start, summary, tips", comment: "Search words for the Overview page")
        case .modules: String(localized: "features, tools, turn on, turn off", comment: "Search words for the Modules page")
        case .home: String(localized: "layout, layouts, arrange, editor", comment: "Search words for the Home page")
        case .learn: String(localized: "tutorial, practice, how to, teach", comment: "Search words for the Learn page")
        case .statistics: String(localized: "stats, numbers, charts", comment: "Search words for the Statistics page")
        case .general: String(localized: "app, basics", comment: "Search words for the General page")
        case .notch: String(localized: "behavior, behaviour, open, close", comment: "Search words for the Notch page")
        case .keyboard: String(localized: "keys, hotkey", comment: "Search words for the Keyboard page")
        case .help: String(localized: "support, troubleshooting, problems, FAQ, fix", comment: "Search words for the Help page")
        case .about: String(localized: "version, app info", comment: "Search words for the About page")
        }
    }

    private static var modules: [AppSearchItem] {
        ModuleArrangement.knownModules.map { id in
            let info = ModuleCatalog.info(id)
            return AppSearchItem(id: "module.\(id)", kind: .module, title: info.title, place: AppSection.modules.title,
                                 symbol: info.symbol, aliases: words(moduleNames(id)), keywords: info.keywords, destination: .module(id))
        }
    }

    /// What people call a module when they don't know its name; these find it ahead of anything that only
    /// mentions the word.
    private static func moduleNames(_ moduleID: String) -> String {
        switch moduleID {
        case "nowPlaying": String(localized: "music, music player, songs", comment: "Other names for the Now Playing module in the search, separated by commas")
        case "shelf": String(localized: "files, file shelf, drop zone", comment: "Other names for the Shelf module in the search, separated by commas")
        case "agents": String(localized: "Claude Code, Codex, Cursor, Devin, coding agents", comment: "Other names for the Agents module in the search, separated by commas")
        case "aiUsage": String(localized: "limits, usage limits, tokens, quota", comment: "Other names for the AI Usage module in the search, separated by commas")
        case "timer": String(localized: "stopwatch, countdown, alarm", comment: "Other names for the Timer module in the search, separated by commas")
        case "keepAwake": String(localized: "caffeine, caffeinate, coffee, stay awake, no sleep", comment: "Other names for the Keep Awake module in the search, separated by commas")
        case "notes": String(localized: "memo, to-do, todo, notepad", comment: "Other names for the Notes module in the search, separated by commas")
        case "calendar": String(localized: "meetings, events, schedule, agenda", comment: "Other names for the Calendar module in the search, separated by commas")
        case "github": String(localized: "pull requests, PRs, issues, reviews, checks, code", comment: "Other names for the GitHub module in the search, separated by commas")
        default: ""
        }
    }

    // MARK: Settings on pages

    private static var settings: [AppSearchItem] {
        [
            setting("overview.notch", String(localized: "Turn the notch on or off"), on: .overview,
                    String(localized: "notch switch, hide notch, show notch, pause, off, on", comment: "Search words")),

            setting("general.launchAtLogin", String(localized: "Launch at login"), on: .general,
                    String(localized: "startup, open at login, auto start", comment: "Search words")),
            setting("general.menuBarIcon", String(localized: "Show menu bar icon"), on: .general,
                    String(localized: "status bar, menu bar, icon", comment: "Search words")),
            setting("general.reduceMotion", String(localized: "Reduce motion"), on: .general,
                    String(localized: "animations, accessibility, calm, springs, wiggle", comment: "Search words")),
            setting("general.updates", String(localized: "Updates"), on: .general,
                    String(localized: "check for updates, automatically, new version, upgrade, check now", comment: "Search words")),

            setting("notch.theme", String(localized: "Theme"), on: .notch,
                    String(localized: "appearance, look, frosted, blur, liquid glass, transparent, transparency, see-through, opacity, clear, tint, monochrome, black, color, colour", comment: "Search words")),
            setting("notch.virtualNotch", String(localized: "Show the virtual notch"), on: .notch,
                    String(localized: "notchless, no notch, virtual notch, older macbook, menu bar, hover", comment: "Search words")),
            setting("notch.clickOnly", String(localized: "Open on click only"), on: .notch,
                    String(localized: "hover, click, accidental, opens by itself", comment: "Search words")),
            setting("notch.openDelay", String(localized: "Open after hovering for"), on: .notch,
                    String(localized: "delay, hover, wait, slow, fast, milliseconds", comment: "Search words")),
            setting("notch.closeDelay", String(localized: "Close after leaving for"), on: .notch,
                    String(localized: "delay, wait, slow, fast, milliseconds", comment: "Search words")),
            setting("notch.navigation", String(localized: "In the open notch, show"), on: .notch,
                    String(localized: "tabs, home, bar, navigation", comment: "Search words")),
            setting("notch.library", String(localized: "Library"), on: .notch,
                    String(localized: "all modules, grid, left, right, side", comment: "Search words")),
            setting("notch.opening", String(localized: "When the notch opens, show"), on: .notch,
                    String(localized: "home, last module, start with", comment: "Search words")),
            setting("notch.order", String(localized: "Order and favorites"), on: .notch,
                    String(localized: "ranking, star, tabs, reorder", comment: "Search words")),
            setting("notch.fullScreen", String(localized: "Hide the notch in full screen"), on: .notch,
                    String(localized: "fullscreen, video, games, movies, watching", comment: "Search words")),
            setting("notch.hiddenApps", String(localized: "Always hide for these apps"), on: .notch,
                    String(localized: "games, apps, fullscreen, exclude, block", comment: "Search words")),
            setting("notch.haptic", String(localized: "Feel a light tap when the notch opens"), on: .notch,
                    String(localized: "haptic, trackpad, force touch, click", comment: "Search words")),

            setting("modules.yourModules", String(localized: "Your modules"), on: .modules,
                    String(localized: "order, ranking, favorites, star, reorder, turn on, turn off, tabs", comment: "Search words")),
            setting("modules.swapSides", String(localized: "Swap sides"), on: .modules,
                    String(localized: "left, right, flip, mirror, beside the notch", comment: "Search words")),
            setting("modules.spots", String(localized: "How the spots work"), on: .modules,
                    String(localized: "beside the notch, left, right, order, which module", comment: "Search words")),

            setting("statistics.clear", String(localized: "Your statistics"), on: .statistics,
                    String(localized: "clear statistics, delete, reset, 90 days", comment: "Search words")),

            setting("about.source", String(localized: "Source code"), on: .about,
                    String(localized: "GitHub, contribute, open source, report a bug", comment: "Search words")),
            setting("about.privacy", String(localized: "Your data stays here"), on: .about,
                    String(localized: "privacy, data, tracking, telemetry", comment: "Search words")),
            setting("about.welcome", String(localized: "Welcome"), on: .about,
                    String(localized: "show welcome again, tour, onboarding, first run, intro", comment: "Search words")),
            setting("about.license", String(localized: "License"), on: .about,
                    String(localized: "GPL, open source, free", comment: "Search words")),
            setting("about.acknowledgements", String(localized: "Acknowledgements"), on: .about,
                    String(localized: "credits, thanks, mediaremote-adapter", comment: "Search words")),
            setting("about.sparkle", String(localized: "Automatic updates"), on: .about,
                    String(localized: "Sparkle, license, credits", comment: "Search words")),
        ]
    }

    // MARK: Settings in a module's sheet

    private static var moduleSettings: [AppSearchItem] {
        [
            moduleSetting("nowPlaying.connection", String(localized: "Connection"),
                          String(localized: "not working, permission, automation, try again, connected, limited", comment: "Search words")),
            moduleSetting("nowPlaying.ears", String(localized: "Show album art and sound bars beside the notch"),
                          String(localized: "artwork, cover, closed notch", comment: "Search words")),
            moduleSetting("nowPlaying.soundBars", String(localized: "Sound bars"),
                          String(localized: "visualizer, equalizer, follow the music, gentle motion", comment: "Search words")),
            moduleSetting("nowPlaying.barsShow", String(localized: "Bars show"),
                          String(localized: "bass, treble, loudness, frequency, spectrum", comment: "Search words"), landsOn: "nowPlaying.soundBars"),
            moduleSetting("nowPlaying.audioRecording", String(localized: "System Audio Recording"),
                          String(localized: "permission, privacy, purple dot, listen", comment: "Search words"), landsOn: "nowPlaying.soundBars"),
            moduleSetting("nowPlaying.peek", String(localized: "Show each new song for a moment"),
                          String(localized: "song change, title, artist, popup", comment: "Search words")),
            moduleSetting("nowPlaying.time", String(localized: "Time on the right"),
                          String(localized: "time left, remaining, duration, song length", comment: "Search words")),
            moduleSetting("nowPlaying.ignored", String(localized: "Ignored apps"),
                          String(localized: "block, exclude, browser, hide app, ignore", comment: "Search words")),

            moduleSetting("shelf.onShelf", String(localized: "On the Shelf now"),
                          String(localized: "clear shelf, empty, items, count", comment: "Search words")),
            moduleSetting("shelf.pinned", String(localized: "Pinned items"),
                          String(localized: "pin, unpin all", comment: "Search words")),
            moduleSetting("shelf.clearKeepsPinned", String(localized: "Clear all keeps pinned items"),
                          String(localized: "pin, clear", comment: "Search words")),
            moduleSetting("shelf.screenshots", String(localized: "Catch new screenshots"),
                          String(localized: "screenshot, screen capture, ⇧⌘5", comment: "Search words")),
            moduleSetting("shelf.dragToTop", String(localized: "Dragging a file to the top"),
                          String(localized: "Mission Control, menu bar, drag", comment: "Search words")),
            moduleSetting("shelf.dragOut", String(localized: "Dragging files out"),
                          String(localized: "copy, move, drag out", comment: "Search words")),
            moduleSetting("shelf.removeAfterDrag", String(localized: "Remove items after dragging them out"),
                          String(localized: "drag out, keep", comment: "Search words")),
            moduleSetting("shelf.duplicates", String(localized: "Adding something already there"),
                          String(localized: "duplicates, same file, again", comment: "Search words")),
            moduleSetting("shelf.autoClear", String(localized: "Clear the Shelf after"),
                          String(localized: "auto clear, expire, old items, clean up", comment: "Search words")),
            moduleSetting("shelf.paste", String(localized: "Paste with ⌘V"),
                          String(localized: "paste, clipboard, command V", comment: "Search words")),
            moduleSetting("shelf.airDrop", String(localized: "Show AirDrop while dragging"),
                          String(localized: "AirDrop, share, send", comment: "Search words")),
            moduleSetting("shelf.count", String(localized: "Show the Shelf's count beside the notch"),
                          String(localized: "count, badge, nearly full", comment: "Search words")),
            moduleSetting("shelf.clipboard", String(localized: "Remember what I copy"),
                          String(localized: "clipboard history, copies, copy history", comment: "Search words")),
            moduleSetting("shelf.copiesToKeep", String(localized: "Copies to keep"),
                          String(localized: "clipboard, history length", comment: "Search words"), landsOn: "shelf.clipboard"),
            moduleSetting("shelf.clipboardSearch", String(localized: "Search copies"),
                          String(localized: "clipboard, search, filter, find, command F", comment: "Search words")),
            moduleSetting("shelf.convert", String(localized: "Convert files"),
                          String(localized: "convert, PDF, JPEG, PNG, MP4, HEIC, format, export", comment: "Search words")),
            moduleSetting("shelf.convertSave", String(localized: "Save converted files"),
                          String(localized: "convert, folder, destination", comment: "Search words"), landsOn: "shelf.convert"),
            moduleSetting("shelf.convertQuality", String(localized: "Quality"),
                          String(localized: "convert, compression, file size, smaller", comment: "Search words"), landsOn: "shelf.convert"),
            moduleSetting("shelf.wordToPDF", String(localized: "Word to PDF (experimental)"),
                          String(localized: "convert, docx, Word, PDF", comment: "Search words"), landsOn: "shelf.convert"),

            moduleSetting("agents.connect", String(localized: "Connect your tools"),
                          String(localized: "hooks, Claude Code, Codex, Cursor, Devin, connect, disconnect", comment: "Search words")),
            moduleSetting("agents.cloud", String(localized: "Cloud accounts"),
                          String(localized: "Devin cloud, Grok Build, GitHub Copilot, token, API key, Keychain", comment: "Search words")),
            moduleSetting("agents.nameBy", String(localized: "Name agents by"),
                          String(localized: "title, last message, branch, names", comment: "Search words")),
            moduleSetting("agents.underName", String(localized: "Under the name"),
                          String(localized: "folder, last message, branch, detail", comment: "Search words")),
            moduleSetting("agents.showFrom", String(localized: "Show agents from"),
                          String(localized: "filter, hide, Claude, Codex, Cursor, Devin", comment: "Search words")),
            moduleSetting("agents.keepFinished", String(localized: "Keep finished agents"),
                          String(localized: "done, completed, clear, how long", comment: "Search words")),
            moduleSetting("agents.steps", String(localized: "Show what each agent is doing"),
                          String(localized: "steps, activity, editing", comment: "Search words")),
            moduleSetting("agents.subagents", String(localized: "Show subagents"),
                          String(localized: "helpers, children", comment: "Search words")),
            moduleSetting("agents.peekNeedsYou", String(localized: "Pop up when an agent needs you"),
                          String(localized: "notification, request, permission, waiting", comment: "Search words")),
            moduleSetting("agents.peekFinished", String(localized: "Pop up when an agent finishes"),
                          String(localized: "notification, done, finished", comment: "Search words")),

            moduleSetting("aiUsage.addFolder", String(localized: "Add an account folder"),
                          String(localized: "accounts, folder, missing account, claude-work", comment: "Search words")),
            moduleSetting("aiUsage.hubs", String(localized: "Usage hubs"),
                          String(localized: "CLIProxyAPI, hub, quota, proxy", comment: "Search words")),
            moduleSetting("aiUsage.ears", String(localized: "Beside the closed notch"),
                          String(localized: "gauge, closed notch", comment: "Search words")),
            moduleSetting("aiUsage.account", String(localized: "Account"),
                          String(localized: "which account, follow", comment: "Search words")),
            moduleSetting("aiUsage.limit", String(localized: "Limit"),
                          String(localized: "session, weekly, 5-hour, closest", comment: "Search words")),
            moduleSetting("aiUsage.warn", String(localized: "Pop up when an account is close to its limit"),
                          String(localized: "warning, notification, running out", comment: "Search words")),
            moduleSetting("aiUsage.reset", String(localized: "Pop up when a limit resets"),
                          String(localized: "reset, notification, refill", comment: "Search words")),

            moduleSetting("timer.beside", String(localized: "Beside the notch"),
                          String(localized: "spot, second spot, by order", comment: "Search words")),
            moduleSetting("timer.shows", String(localized: "What it shows"),
                          String(localized: "ring, end time", comment: "Search words")),
            moduleSetting("timer.numbers", String(localized: "Numbers"),
                          String(localized: "digits, roll, fade, animation", comment: "Search words")),
            moduleSetting("timer.sideBySide", String(localized: "Timer and Stopwatch side by side"),
                          String(localized: "both, together, layout", comment: "Search words")),
            moduleSetting("timer.sound", String(localized: "Sound when a timer ends"),
                          String(localized: "alarm, sound, chime, ring, volume, alert", comment: "Search words")),
            moduleSetting("timer.haptic", String(localized: "Tap the trackpad when a timer ends"),
                          String(localized: "haptic, vibration", comment: "Search words")),
            moduleSetting("timer.whenEnds", String(localized: "When a timer ends"),
                          String(localized: "done, alert, strip, open the notch", comment: "Search words")),
            moduleSetting("timer.fullScreen", String(localized: "When a timer ends in full screen"),
                          String(localized: "fullscreen, games, video", comment: "Search words")),
            moduleSetting("timer.quickTimes", String(localized: "Quick times"),
                          String(localized: "presets, buttons, custom times, add time", comment: "Search words")),

            moduleSetting("keepAwake.screen", String(localized: "Screen"),
                          String(localized: "display, lock, dim, screen saver, stays on", comment: "Search words")),
            moduleSetting("keepAwake.agents", String(localized: "Turn on while AI agents work"),
                          String(localized: "automatic, Claude, Codex, agents", comment: "Search words")),
            moduleSetting("keepAwake.converts", String(localized: "Turn on while a file converts"),
                          String(localized: "convert, automatic", comment: "Search words")),
            moduleSetting("keepAwake.battery", String(localized: "Low battery level"),
                          String(localized: "percent, cutoff", comment: "Search words")),
            moduleSetting("keepAwake.lowBattery", String(localized: "At the low battery level"),
                          String(localized: "stop, keep going", comment: "Search words"), landsOn: "keepAwake.battery"),
            moduleSetting("keepAwake.plugIn", String(localized: "When you plug in"),
                          String(localized: "charger, turn back on", comment: "Search words"), landsOn: "keepAwake.battery"),
            moduleSetting("keepAwake.warn", String(localized: "Warn me to plug in"),
                          String(localized: "low battery, warning", comment: "Search words")),
            moduleSetting("keepAwake.warnFullScreen", String(localized: "Show battery warnings in full screen"),
                          String(localized: "fullscreen, games, video, low battery, warning", comment: "Search words"), landsOn: "keepAwake.warn"),
            moduleSetting("keepAwake.reopen", String(localized: "If PancakeNotch quits"),
                          String(localized: "restart, relaunch, crash, remember", comment: "Search words")),

            moduleSetting("calendar.connect", String(localized: "Apple Calendar"),
                          String(localized: "connect calendar, full access", comment: "Search words")),
            moduleSetting("calendar.add", String(localized: "Add event"),
                          String(localized: "save event, new meeting", comment: "Search words")),
            moduleSetting("calendar.shown", String(localized: "Calendars in the notch"),
                          String(localized: "choose calendars, hide calendar", comment: "Search words"), landsOn: "calendar.connect"),

            moduleSetting("github.account", String(localized: "GitHub account"),
                          String(localized: "connect, sign in, GitHub CLI, gh, token", comment: "Search words")),
            moduleSetting("github.pullRequests", String(localized: "Show pull requests"),
                          String(localized: "filter, needs action, all open, everything, reviews, ready to merge", comment: "Search words")),
            moduleSetting("github.issues", String(localized: "Show issues"),
                          String(localized: "filter, assigned, mentioned, mentions", comment: "Search words")),
            moduleSetting("github.count", String(localized: "Show a count beside the notch"),
                          String(localized: "ear, badge, review count, checks, merged", comment: "Search words")),
            moduleSetting("github.alerts", String(localized: "Tell me when"),
                          String(localized: "notifications, review requested, checks fail, merged, mentioned, popup", comment: "Search words")),

            moduleSetting("notes.shelfText", String(localized: "Text dropped on the Shelf"),
                          String(localized: "txt, markdown, md, drop text", comment: "Search words")),
            moduleSetting("notes.order", String(localized: "Order"),
                          String(localized: "sort, newest, oldest, last edited", comment: "Search words")),
            moduleSetting("notes.newNote", String(localized: "Start a new note when Notes opens"),
                          String(localized: "blank note, quick note", comment: "Search words")),
            moduleSetting("notes.searchField", String(localized: "Search field"),
                          String(localized: "find, ⌘F, search bar", comment: "Search words")),
            moduleSetting("notes.searchIn", String(localized: "Search in"),
                          String(localized: "titles only, full text", comment: "Search words")),
            moduleSetting("notes.keepSearch", String(localized: "Keep the search when the notch closes"),
                          String(localized: "remember search", comment: "Search words")),
            moduleSetting("notes.counts", String(localized: "Show text counts"),
                          String(localized: "word count, characters", comment: "Search words")),
        ]
    }

    // MARK: Keyboard shortcuts, lessons and Help

    private static var shortcuts: [AppSearchItem] {
        let shelf = String(localized: "Shelf", comment: "Module name")
        return [
            shortcut("keyboard.notch", String(localized: "Open and close the notch"), keys: nil,
                     String(localized: "global, toggle, record shortcut", comment: "Search words")),
            shortcut("keyboard.modules", String(localized: "Jump to a module"), keys: nil,
                     String(localized: "module shortcut, shelf, notes, timer, now playing, agents, keep awake, calendar, direct, hotkey", comment: "Search words")),
            shortcut("keyboard.search", String(localized: "Search PancakeNotch"), keys: "⌘K",
                     String(localized: "find, command K, palette", comment: "Search words")),
            shortcut("keyboard.shelfPreview", String(localized: "Preview or edit the selected item"), keys: "↩",
                     shelf + ", " + String(localized: "Quick Look, space, return", comment: "Search words")),
            shortcut("keyboard.shelfOpen", String(localized: "Open files in their default apps"), keys: "⌘O", shelf),
            shortcut("keyboard.shelfCopyPaths", String(localized: "Copy selected file paths"), keys: "⌥⌘C",
                     shelf + ", " + String(localized: "copy path, pathname", comment: "Search words")),
            shortcut("keyboard.shelfMove", String(localized: "Move the selection"), keys: "← →",
                     shelf + ", " + String(localized: "arrows, shift", comment: "Search words")),
            shortcut("keyboard.shelfSelectAll", String(localized: "Select everything"), keys: "⌘A",
                     shelf + ", " + String(localized: "select all", comment: "Search words")),
            shortcut("keyboard.shelfRemove", String(localized: "Remove from the Shelf"), keys: "⌫", shelf),
            shortcut("keyboard.shelfBack", String(localized: "Go back, then close"), keys: "esc",
                     shelf + ", " + String(localized: "escape", comment: "Search words")),
            shortcut("keyboard.pages", String(localized: "Jump to a page"), keys: "⌘1 – 9",
                     String(localized: "sidebar, switch page, navigate", comment: "Search words")),
            shortcut("keyboard.close", String(localized: "Close the window"), keys: "⌘W",
                     String(localized: "quit window, background", comment: "Search words")),
        ]
    }

    private static var lessons: [AppSearchItem] {
        Lesson.all.map { lesson in
            let module = ModuleArrangement.knownModules.contains(lesson.id.rawValue) ? ModuleCatalog.info(lesson.id.rawValue).keywords : []
            return AppSearchItem(id: "lesson.\(lesson.id.rawValue)", kind: .lesson, title: lesson.title, place: AppSection.learn.title,
                                 symbol: lesson.symbol, keywords: words(lessonWords) + module, details: [lesson.summary] + lesson.steps.map(\.title),
                                 destination: .lesson(lesson.id))
        }
    }

    private static let lessonWords = String(localized: "lesson, learn, try it", comment: "Search words for every lesson")

    private static var help: [AppSearchItem] {
        [
            helpTopic("help.notch", String(localized: "The notch doesn't appear"),
                      String(localized: "missing, not showing, gone, invisible, external display", comment: "Search words")),
            helpTopic("help.beside", String(localized: "Beside the notch"),
                      String(localized: "spots, left, right, icons next to the notch, order", comment: "Search words")),
            helpTopic("help.home", String(localized: "Home and widgets"),
                      String(localized: "widgets, house, empty home", comment: "Search words")),
            helpTopic("help.library", String(localized: "A module isn't in the bar"),
                      String(localized: "missing module, tabs, bar full, Library, favorites", comment: "Search words")),
            helpTopic("help.music", String(localized: "Music doesn't show"),
                      String(localized: "Spotify, Apple Music, not playing, Now Playing, automation, permission", comment: "Search words")),
            helpTopic("help.shelf", String(localized: "The Shelf"),
                      String(localized: "drop, Mission Control, Convert, screenshots, clipboard, full", comment: "Search words")),
            helpTopic("help.agents", String(localized: "Agents"),
                      String(localized: "Claude, Codex, allow, deny", comment: "Search words")),
            helpTopic("help.connect", String(localized: "Connecting your AI tools"),
                      String(localized: "hooks, connect, disconnect, Claude Code, Codex, Cursor, Devin", comment: "Search words")),
            helpTopic("help.aiUsage", String(localized: "AI Usage"),
                      String(localized: "accounts, limits, tokens, hubs, API value", comment: "Search words")),
            helpTopic("help.timer", String(localized: "Timer"),
                      String(localized: "sound, alarm, didn't hear, sleep", comment: "Search words")),
            helpTopic("help.keepAwake", String(localized: "Keep Awake"),
                      String(localized: "lid, sleep, lock screen, agents", comment: "Search words")),
            helpTopic("help.notes", String(localized: "Notes"),
                      String(localized: "deleted, undo, text file", comment: "Search words")),
            helpTopic("help.shortcut", String(localized: "The keyboard shortcut"),
                      String(localized: "hotkey, keys", comment: "Search words")),
            helpTopic("help.updates", String(localized: "Updates"),
                      String(localized: "check for updates, new version", comment: "Search words")),
            helpTopic("help.startOver", String(localized: "Start over"),
                      String(localized: "welcome, onboarding, reset, tour, Learn box", comment: "Search words")),
            helpTopic("help.stillStuck", String(localized: "Still stuck?"),
                      String(localized: "report a bug, contact, GitHub issue, website, can't find, search", comment: "Search words")),
        ]
    }

    // MARK: Building items

    private static func setting(_ id: String, _ title: String, on page: AppSection, _ keywords: String) -> AppSearchItem {
        AppSearchItem(id: id, kind: .setting, title: title, place: page.title, symbol: page.symbol,
                      keywords: words(keywords), destination: .page(page, row: id))
    }

    /// A row in a module's settings; the ID starts with the module's ("timer.sound").
    /// `landsOn`: for a row that shows only while another setting is on, that setting's row, which always shows.
    private static func moduleSetting(_ id: String, _ title: String, _ keywords: String, landsOn row: String? = nil) -> AppSearchItem {
        let moduleID = String(id.prefix { $0 != "." })
        let info = ModuleCatalog.info(moduleID)
        return AppSearchItem(id: id, kind: .setting, title: title, place: info.title, symbol: info.symbol,
                             keywords: words(keywords), destination: .module(moduleID, row: row ?? id))
    }

    private static func statistics(_ id: String, _ title: String, _ keywords: String, needs moduleID: String? = nil) -> AppSearchItem {
        AppSearchItem(id: id, kind: .page, title: title, place: AppSection.statistics.title, symbol: AppSection.statistics.symbol,
                      keywords: words(keywords), destination: .page(.statistics, row: id), needsModule: moduleID)
    }

    private static func shortcut(_ id: String, _ title: String, keys: String?, _ keywords: String) -> AppSearchItem {
        AppSearchItem(id: id, kind: .shortcut, title: title, place: AppSection.keyboard.title, symbol: AppSection.keyboard.symbol,
                      keywords: words(keywords), keys: keys, destination: .page(.keyboard, row: id))
    }

    private static func helpTopic(_ id: String, _ title: String, _ keywords: String) -> AppSearchItem {
        AppSearchItem(id: id, kind: .help, title: title, place: AppSection.help.title, symbol: AppSection.help.symbol,
                      keywords: words(keywords), destination: .page(.help, row: id))
    }

    /// "music, song" → ["music", "song"].
    nonisolated private static func words(_ list: String) -> [String] {
        list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
