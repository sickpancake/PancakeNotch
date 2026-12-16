import AgentsCore
import ConvertKit
import ModuleShelf
import NotchCore
import NowPlayingCore
import SwiftUI

/// Quick fixes for the common problems (ADR-0027). Each card checks how things are right now and
/// offers the fix that applies, so no button shows that can't help. The website has the long answers.
struct HelpView: View {
    let context: AppContext
    @Environment(\.openURL) private var openURL

    private var navigation: AppNavigation { context.navigation }

    var body: some View {
        AppPage(
            title: String(localized: "Help"),
            subtitle: String(localized: "Quick fixes for the common problems. Each one checks how things are right now.")
        ) {
            notchCard
                .searchTarget("help.notch", cornerRadius: 24, inset: -8)
            besideNotchCard
                .searchTarget("help.beside", cornerRadius: 24, inset: -8)
            homeCard
                .searchTarget("help.home", cornerRadius: 24, inset: -8)
            libraryCard
                .searchTarget("help.library", cornerRadius: 24, inset: -8)
            musicCard
                .searchTarget("help.music", cornerRadius: 24, inset: -8)
            shelfCard
                .searchTarget("help.shelf", cornerRadius: 24, inset: -8)
            agentsCard
                .searchTarget("help.agents", cornerRadius: 24, inset: -8)
            connectCard
                .searchTarget("help.connect", cornerRadius: 24, inset: -8)
            aiUsageCard
                .searchTarget("help.aiUsage", cornerRadius: 24, inset: -8)
            timerCard
                .searchTarget("help.timer", cornerRadius: 24, inset: -8)
            keepAwakeCard
                .searchTarget("help.keepAwake", cornerRadius: 24, inset: -8)
            notesCard
                .searchTarget("help.notes", cornerRadius: 24, inset: -8)
            shortcutCard
                .searchTarget("help.shortcut", cornerRadius: 24, inset: -8)
            updatesCard
                .searchTarget("help.updates", cornerRadius: 24, inset: -8)
            startOverCard
                .searchTarget("help.startOver", cornerRadius: 24, inset: -8)
            stillStuckCard
                .searchTarget("help.stillStuck", cornerRadius: 24, inset: -8)
        }
    }

    // MARK: The notch

    @ViewBuilder
    private var notchCard: some View {
        let preferences = context.preferences
        SettingsCard(header: String(localized: "The notch doesn't appear")) {
            if !preferences.notchEnabled {
                SettingsRow(
                    title: String(localized: "The notch is switched off"),
                    subtitle: String(localized: "Turn it on and it's back straight away.")
                ) {
                    Button(String(localized: "Turn It On")) { preferences.notchEnabled = true }
                }
            } else {
                SettingsRow(
                    title: String(localized: "The notch is switched on"),
                    subtitle: preferences.openOnClickOnly
                        ? String(localized: "Hovering is off. Click the notch to open it.")
                        : String(localized: "Rest the pointer on the notch at the top of the screen to open it.")
                ) {
                    StatusCheck()
                }
            }
            SettingsRow(
                title: String(localized: "Use the MacBook's own screen"),
                subtitle: String(localized: "With an external display, move the pointer up to the top of the MacBook's screen.")
            ) {
                EmptyView()
            }
            if preferences.fullScreenHiding != .never {
                SettingsRow(
                    title: String(localized: "It hides in full screen"),
                    subtitle: preferences.fullScreenHiding == .always
                        ? String(localized: "Set to hide whenever an app fills the screen. Your keyboard shortcut still opens it, except over apps on your hide list.")
                        : String(localized: "While a full-screen video plays, it hides until you move the pointer.")
                ) {
                    Button(String(localized: "Notch Settings")) { navigation.section = .notch }
                }
            }
            MoreOnlineRow(topic: .notchNotShowing)
        }
    }

    // MARK: Beside the notch

    /// Who gets the two spots beside the closed notch (ADR-0011's ear rules), with the sides as set now.
    @ViewBuilder
    private var besideNotchCard: some View {
        let swapped = context.arrangement.swapsEarSides
        SettingsCard(header: String(localized: "Beside the notch")) {
            SettingsRow(
                title: String(localized: "Your order decides"),
                subtitle: swapped
                    ? String(localized: "The first two modules in your list that have something to show get the spots beside the notch, and anything waiting for you (an agent that needs you, a finished timer) comes first. Sides are swapped, so the first spot is on the right.")
                    : String(localized: "The first two modules in your list that have something to show get the spots beside the notch, and anything waiting for you (an agent that needs you, a finished timer) comes first. The first spot is on the left.")
            ) {
                Button(String(localized: "Open Modules")) { navigation.section = .modules }
            }
            SettingsRow(
                title: String(localized: "Some have a set spot"),
                subtitle: String(localized: "Keep Awake takes the first spot and the Timer the second, so your top module keeps its place, unless the Timer's Beside the notch setting is By order or Don't show. Something waiting for you can borrow Keep Awake's spot. The others wait until a spot is free.")
            ) {
                EmptyView()
            }
            MoreOnlineRow(topic: .besideTheNotch)
        }
    }

    // MARK: Home

    /// Home's state right now: off with tabs only, empty, or there; and how to arrange it.
    @ViewBuilder
    private var homeCard: some View {
        let arrangement = context.arrangement
        SettingsCard(header: String(localized: "Home and widgets")) {
            if arrangement.navigation == .tabs {
                SettingsRow(
                    title: String(localized: "Home is off"),
                    subtitle: String(localized: "The open notch shows tabs only. Pick Home and tabs, or Home, under In the open notch, show.")
                ) {
                    Button(String(localized: "Show Home")) { arrangement.navigation = .tabsAndMenu }
                }
            } else if context.home.layout.isEmpty {
                SettingsRow(
                    title: String(localized: "Home is empty"),
                    subtitle: String(localized: "Add widgets on the Home page, or start from a ready-made layout there.")
                ) {
                    Button(String(localized: "Open Home")) { navigation.section = .home }
                }
            } else {
                SettingsRow(
                    title: String(localized: "Click the house in the open notch"),
                    subtitle: String(localized: "Home shows your modules as widgets. Click one to open its module; drag them around on the Home page here.")
                ) {
                    Button(String(localized: "Open Home")) { navigation.section = .home }
                }
            }
            MoreOnlineRow(topic: .home)
        }
    }

    // MARK: Library

    /// Where every module is (ADR-0045): favorites the bar has no room for, or how to get to the Library.
    @ViewBuilder
    private var libraryCard: some View {
        let missing = context.favoritesWithoutTab?() ?? []
        SettingsCard(header: String(localized: "A module isn't in the bar")) {
            if !missing.isEmpty {
                let names = missing.map { AppContext.moduleInfo($0).title }.formatted(.list(type: .and))
                SettingsRow(
                    title: String(localized: "The bar is full"),
                    subtitle: missing.count == 1
                        ? String(localized: "\(names) has no room for a tab, so it's in the Library. Remove a favorite on the Modules page to give it one.", comment: "Help: one favorite without a tab")
                        : String(localized: "\(names) have no room for tabs, so they're in the Library. Remove a favorite on the Modules page to make room.", comment: "Help: favorites without a tab; the names come first")
                ) {
                    Button(String(localized: "Open Modules")) { navigation.section = .modules }
                }
            }
            SettingsRow(
                title: String(localized: "Every module is in the Library"),
                subtitle: String(localized: "Click the grid at the top left of the open notch, or swipe sideways on Home. Type a module's name, or a word like music or files, and press Return.")
            ) {
                EmptyView()
            }
            MoreOnlineRow(topic: .library)
        }
    }

    // MARK: Music

    @ViewBuilder
    private var musicCard: some View {
        let settings = context.nowPlayingSettings
        let center = context.nowPlaying
        SettingsCard(header: String(localized: "Music doesn't show")) {
            if !settings.isEnabled {
                SettingsRow(
                    title: String(localized: "Now Playing is switched off"),
                    subtitle: String(localized: "Turn it on to see and control what's playing in the notch.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.isEnabled = true }
                }
            } else {
                switch center.connection {
                case .connected, .practice:
                    SettingsRow(
                        title: String(localized: "Now Playing is connected"),
                        subtitle: String(localized: "Play something in Music, Spotify or your browser and it shows up in the notch.")
                    ) {
                        StatusCheck()
                    }
                case .starting:
                    SettingsRow(title: String(localized: "Connecting…"), subtitle: String(localized: "This takes a second or two.")) {
                        EmptyView()
                    }
                case .limited:
                    SettingsRow(
                        title: String(localized: "Only Music and Spotify show"),
                        subtitle: String(localized: "macOS isn't sharing what other apps play right now. Trying again often fixes it.")
                    ) {
                        Button(String(localized: "Try Again")) { center.retryConnection() }
                    }
                case .unavailable:
                    SettingsRow(
                        title: String(localized: "PancakeNotch can't see what's playing"),
                        subtitle: String(localized: "Trying again often fixes it. If not, quit PancakeNotch and open it again.")
                    ) {
                        Button(String(localized: "Try Again")) { center.retryConnection() }
                    }
                }
                if center.needsAutomationPermission {
                    SettingsRow(
                        title: String(localized: "Allow control of Music and Spotify"),
                        subtitle: String(localized: "macOS asked once. To change your answer, switch PancakeNotch on under Automation.")
                    ) {
                        Button(String(localized: "Allow Control…")) { HelpLinks.openAutomationSettings() }
                    }
                }
            }
            MoreOnlineRow(topic: .musicNotDetected)
        }
    }

    // MARK: Shelf

    @ViewBuilder
    private var shelfCard: some View {
        let settings = context.shelfSettings
        let store = context.shelfStore
        SettingsCard(header: String(localized: "The Shelf")) {
            if !settings.isEnabled {
                SettingsRow(
                    title: String(localized: "The Shelf is switched off"),
                    subtitle: String(localized: "Turn it on to keep files, text and links in the notch.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.isEnabled = true }
                }
            } else {
                if settings.dragToTop == .allowMissionControl {
                    SettingsRow(
                        title: String(localized: "Mission Control can open instead"),
                        subtitle: String(localized: "Dragging into the menu bar can open Mission Control, because Shelf settings let the pointer reach it. Drop a little lower, on the open notch, or let the Shelf keep the pointer below the menu bar.")
                    ) {
                        Button(String(localized: "Keep Mission Control Away")) { settings.dragToTop = .openShelf }
                    }
                } else {
                    SettingsRow(
                        title: String(localized: "A drop doesn't land"),
                        subtitle: String(localized: "While you drag something to the notch, the pointer stops just below the menu bar so Mission Control doesn't start. Let go over the open notch.")
                    ) {
                        EmptyView()
                    }
                }
                if settings.convertEnabled {
                    SettingsRow(
                        title: String(localized: "Convert says \"Too big\""),
                        subtitle: String(localized: "Converting runs in a small helper so PancakeNotch stays light. Set Quality to Smaller file in Shelf settings and big photos shrink enough to fit.")
                    ) {
                        Button(String(localized: "Use Smaller File")) { settings.convertQuality = .smaller }
                            .disabled(settings.convertQuality == .smaller)
                    }
                }
                if settings.catchesScreenshots {
                    SettingsRow(
                        title: String(localized: "A screenshot doesn't land on the Shelf"),
                        subtitle: String(localized: "Only screenshots from your Mac's own tool (⇧⌘3, ⇧⌘4, ⇧⌘5) are caught, from the folder it saves to. If macOS asked about that folder and you said no, turn PancakeNotch on under Files and Folders.")
                    ) {
                        Button(String(localized: "Open Files and Folders")) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                SettingsRow(
                    title: String(localized: "An item disappeared"),
                    subtitle: String(localized: "The Shelf only remembers where files are. Moved or renamed files stay; a deleted file leaves the Shelf the next time the notch opens.")
                ) {
                    EmptyView()
                }
                SettingsRow(
                    title: store.items.count >= ShelfStore.capacity
                        ? String(localized: "The Shelf is full")
                        : String(localized: "It holds \(ShelfStore.capacity) items"),
                    subtitle: String(localized: "\(store.items.count) of \(ShelfStore.capacity) now. When it's full, the notch shows what didn't fit and lets you make room.")
                ) {
                    EmptyView()
                }
                SettingsRow(
                    title: settings.remembersCopies
                        ? String(localized: "Finding something you copied")
                        : String(localized: "Clipboard history is off"),
                    subtitle: settings.remembersCopies
                        ? String(localized: "Open the Shelf and click Clipboard, or press Tab. Passwords and other private copies are skipped, and the history is forgotten when PancakeNotch quits, except copies you pinned.")
                        : String(localized: "Turn on Remember what I copy in Shelf settings to keep your last few copies in the Shelf.")
                ) {
                    if !settings.remembersCopies {
                        Button(String(localized: "Turn On")) { settings.remembersCopies = true }
                    }
                }
            }
            MoreOnlineRow(topic: .shelf)
        }
    }

    // MARK: Agents and AI Usage

    @ViewBuilder
    private var agentsCard: some View {
        let settings = context.agentsSettings
        SettingsCard(header: String(localized: "Agents")) {
            if !settings.agentsEnabled {
                SettingsRow(
                    title: String(localized: "Agents is switched off"),
                    subtitle: String(localized: "Turn it on to see your AI agents in the notch and answer their requests.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.agentsEnabled = true }
                }
            } else {
                SettingsRow(
                    title: String(localized: "What Agents shows"),
                    subtitle: String(localized: "Every Claude Code, Codex, Cursor and Devin thread: working, needs you or done, with its subagents tucked under it. Allow once or Deny a request right in the notch, or click a thread to go to its app.")
                ) {
                    EmptyView()
                }
            }
            MoreOnlineRow(topic: .agents)
        }
    }

    private func connectedNote(_ tool: AgentTool) -> String {
        switch tool {
        case .codex: String(localized: "In Codex, type /hooks once and trust PancakeNotch's hooks. Disconnect takes the helper out again.")
        case .devin: String(localized: "New Devin sessions show up, except in a workspace opened in Restricted Mode. Disconnect takes the helper out again.")
        case .claude, .cursor, .github: String(localized: "Disconnect takes the helper out again and leaves everything else in its hooks alone.")
        }
    }

    /// What Connect does, and a Disconnect for each tool that has it.
    @ViewBuilder
    private var connectCard: some View {
        let connector = context.connector
        let connected = AgentTool.allCases.filter { connector.state($0) == .connected }
        SettingsCard(header: String(localized: "Connecting your AI tools")) {
            SettingsRow(
                title: String(localized: "What Connect does"),
                subtitle: String(localized: "It adds a small helper to the tool's hooks, so alerts are instant and you can Allow once or Deny right in the notch. Without it, Claude Code and Codex are followed from their own files.")
            ) {
                EmptyView()
            }
            ForEach(connected, id: \.self) { tool in
                SettingsRow(
                    title: String(localized: "\(tool.name) is connected"),
                    subtitle: connectedNote(tool)
                ) {
                    Button(String(localized: "Disconnect")) { connector.disconnect(tool) }
                        .accessibilityLabel(Text("Disconnect \(tool.name)"))
                }
            }
            if connected.isEmpty {
                SettingsRow(
                    title: String(localized: "Nothing is connected"),
                    subtitle: String(localized: "Connect a tool in Modules, under Agents settings.")
                ) {
                    Button(String(localized: "Open Modules")) { navigation.section = .modules }
                }
            }
            if let problem = connector.problem {
                SettingsRow(title: String(localized: "That didn't work"), subtitle: problem) {
                    EmptyView()
                }
            }
            MoreOnlineRow(topic: .agentsConnect)
        }
        .onAppear { connector.refresh() }
    }

    @ViewBuilder
    private var aiUsageCard: some View {
        let settings = context.agentsSettings
        SettingsCard(header: String(localized: "AI Usage")) {
            if !settings.usageEnabled {
                SettingsRow(
                    title: String(localized: "AI Usage is switched off"),
                    subtitle: String(localized: "Turn it on to see your plan limits and how many tokens you use.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.usageEnabled = true }
                }
            }
            SettingsRow(
                title: String(localized: "How it finds your accounts"),
                subtitle: String(localized: "It looks for Claude Code and Codex folders in your home folder, like .claude and .codex. Missing one? Add its folder under AI Usage settings in Modules.")
            ) {
                EmptyView()
            }
            SettingsRow(
                title: String(localized: "What API value means"),
                subtitle: String(localized: "What your tokens would cost if you paid per use. Plan accounts, like Claude Pro or Max and ChatGPT Plus or Pro, don't pay it.")
            ) {
                EmptyView()
            }
            SettingsRow(
                title: String(localized: "Usage hubs"),
                subtitle: String(localized: "Choose Add Usage Hub in the AI Usage settings under Modules. Then choose Hubs in the open notch to see each linked account and its quotas.")
            ) {
                EmptyView()
            }
            SettingsRow(
                title: String(localized: "Local history and hub connections"),
                subtitle: String(localized: "Local token history stays on this Mac. For a hub you connect, PancakeNotch requests linked accounts and quotas. Any key you supply stays in Keychain and goes only to that hub.")
            ) {
                EmptyView()
            }
            MoreOnlineRow(topic: .aiUsage)
        }
    }

    // MARK: Keep Awake

    @ViewBuilder
    private var keepAwakeCard: some View {
        let settings = context.keepAwakeSettings
        SettingsCard(header: String(localized: "Keep Awake")) {
            if !settings.isEnabled {
                SettingsRow(
                    title: String(localized: "Keep Awake is switched off"),
                    subtitle: String(localized: "Turn it on to keep your Mac from falling asleep while something runs.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.isEnabled = true }
                }
            } else {
                SettingsRow(
                    title: String(localized: "My Mac slept when I closed the lid"),
                    subtitle: String(localized: "Closing a MacBook's lid, Apple menu › Sleep or a nearly empty battery still put it to sleep. Keep Awake stops it falling asleep on its own.")
                ) {
                    EmptyView()
                }
                if settings.screen == .staysOn {
                    SettingsRow(
                        title: String(localized: "The screen didn't lock"),
                        subtitle: String(localized: "While Keep Awake keeps the screen on, it won't lock by itself. Press Control-Command-Q to lock it, or let the screen sleep.")
                    ) {
                        Button(String(localized: "Let It Sleep")) { settings.screen = .canTurnOff }
                    }
                }
                if settings.whileAgentsWork, !context.agentsSettings.agentsEnabled {
                    SettingsRow(
                        title: String(localized: "It doesn't turn on for agents"),
                        subtitle: String(localized: "That needs the Agents module, which is off.")
                    ) {
                        Button(String(localized: "Turn On Agents")) { context.agentsSettings.agentsEnabled = true }
                    }
                }
            }
            MoreOnlineRow(topic: .keepAwake)
        }
    }

    // MARK: Notes

    @ViewBuilder
    private var notesCard: some View {
        let settings = context.notesSettings
        SettingsCard(header: String(localized: "Notes")) {
            if !settings.isEnabled {
                SettingsRow(
                    title: String(localized: "Notes is switched off"),
                    subtitle: String(localized: "Turn it on to write notes for later right in the notch.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.isEnabled = true }
                }
            } else {
                SettingsRow(
                    title: String(localized: "A text file stayed on the Shelf"),
                    subtitle: settings.shelfText == .off
                        ? String(localized: "Text dropped on the Shelf is set to stay there. Choose Text files in Notes' settings to turn .txt files into notes.")
                        : String(localized: "Only text files up to 256 KB become notes. Bigger files, other kinds of file and links stay on the Shelf. You can also drop them on Notes itself.")
                ) {
                    if settings.shelfText == .off {
                        Button(String(localized: "Use Text Files")) { settings.shelfText = .textFiles }
                    }
                }
                SettingsRow(
                    title: String(localized: "I deleted a note by mistake"),
                    subtitle: String(localized: "Click Undo on the Notes page right after deleting. It goes away when the notch closes.")
                ) {
                    EmptyView()
                }
            }
            MoreOnlineRow(topic: .notes)
        }
    }

    // MARK: Timer

    @ViewBuilder
    private var timerCard: some View {
        let settings = context.timerSettings
        SettingsCard(header: String(localized: "Timer")) {
            if !settings.isEnabled {
                SettingsRow(
                    title: String(localized: "Timer is switched off"),
                    subtitle: String(localized: "Turn it on for a timer and a stopwatch in the notch.")
                ) {
                    Button(String(localized: "Turn It On")) { settings.isEnabled = true }
                }
            } else {
                if settings.sound.isEmpty {
                    SettingsRow(
                        title: String(localized: "No sound is chosen"),
                        subtitle: String(localized: "A timer that ends shows Done, but stays silent. Pick a sound in Timer settings.")
                    ) {
                        Button(String(localized: "Open Modules")) { navigation.section = .modules }
                    }
                } else {
                    SettingsRow(
                        title: String(localized: "Didn't hear it?"),
                        subtitle: String(localized: "The sound plays at your Mac's alert volume, through the speaker chosen for sound effects. Both are in System Settings › Sound.")
                    ) {
                        EmptyView()
                    }
                }
                if settings.earPlacement == .off {
                    SettingsRow(
                        title: String(localized: "A running timer doesn't show beside the notch"),
                        subtitle: String(localized: "Beside the notch is set to Don't show. A finished timer still shows Done.")
                    ) {
                        Button(String(localized: "Show It")) { settings.earPlacement = .second }
                    }
                }
                SettingsRow(
                    title: String(localized: "It keeps time while the Mac sleeps"),
                    subtitle: String(localized: "And after you quit. A timer that ended meanwhile shows Done, with the time it ended, as soon as the Mac wakes or PancakeNotch opens.")
                ) {
                    EmptyView()
                }
            }
            MoreOnlineRow(topic: .timer)
        }
    }

    // MARK: Keyboard shortcut

    @ViewBuilder
    private var shortcutCard: some View {
        SettingsCard(header: String(localized: "The keyboard shortcut")) {
            if let hotKey = context.shortcuts.shortcut {
                SettingsRow(
                    title: String(localized: "Your shortcut is \(hotKey.displayString)"),
                    subtitle: String(localized: "If it does nothing, another app may already use it. Pick a different one.")
                ) {
                    Button(String(localized: "Change Shortcut")) { navigation.section = .keyboard }
                }
            } else {
                SettingsRow(
                    title: String(localized: "No shortcut yet"),
                    subtitle: String(localized: "Set one to open the notch from anywhere, even while it's hidden in full screen.")
                ) {
                    Button(String(localized: "Set a Shortcut")) { navigation.section = .keyboard }
                }
            }
        }
    }

    // MARK: Updates

    private var updatesCard: some View {
        UpdatesCard(updates: context.updates)
    }

    // MARK: Start over

    @ViewBuilder
    private var startOverCard: some View {
        SettingsCard(header: String(localized: "Start over")) {
            SettingsRow(
                title: String(localized: "The welcome"),
                subtitle: String(localized: "The short first-run tour of the notch basics.")
            ) {
                Button(String(localized: "Show Welcome Again")) { context.progress.showWelcomeAgain() }
            }
            SettingsRow(
                title: String(localized: "Practice in Learn"),
                subtitle: String(localized: "Hands-on lessons for the notch, the Shelf, Now Playing, Agents, AI Usage and the Timer.")
            ) {
                Button(String(localized: "Open Learn")) { navigation.section = .learn }
            }
            if context.progress.homeBoxHidden {
                SettingsRow(
                    title: String(localized: "The Learn box on Overview"),
                    subtitle: String(localized: "You hid it. It shows how many lessons are done.")
                ) {
                    Button(String(localized: "Show It Again")) { context.progress.homeBoxHidden = false }
                }
            }
        }
    }

    // MARK: Still stuck

    @ViewBuilder
    private var stillStuckCard: some View {
        SettingsCard(
            header: String(localized: "Still stuck?"),
            footer: String(localized: "The report opens in your browser with your app version, macOS version and Mac model filled in. Nothing is sent until you submit it.")
        ) {
            SettingsRow(
                title: String(localized: "Can't find a setting?"),
                subtitle: String(localized: "Search for it: type a word like music or battery and go straight there. ⌘K works on every page.")
            ) {
                Button(String(localized: "Search")) { navigation.search.open() }
                    .accessibilityHint(Text("Opens the search over this window."))
            }
            SettingsRow(
                title: String(localized: "Online help"),
                subtitle: String(localized: "Step-by-step answers for everything above, and more.")
            ) {
                Button { openURL(HelpLinks.helpPage) } label: {
                    Label(String(localized: "Open Help Site"), systemImage: "arrow.up.right")
                        .labelStyle(TrailingIconLabelStyle())
                }
            }
            SettingsRow(
                title: String(localized: "Report a problem"),
                subtitle: String(localized: "Tell us what happened on GitHub.")
            ) {
                Button { openURL(HelpLinks.reportProblem) } label: {
                    Label(String(localized: "Report a Problem"), systemImage: "arrow.up.right")
                        .labelStyle(TrailingIconLabelStyle())
                }
            }
        }
    }
}

/// The last row of a card: the topic's longer answer on the website.
private struct MoreOnlineRow: View {
    let topic: HelpTopic
    @Environment(\.openURL) private var openURL

    var body: some View {
        SettingsRow(title: String(localized: "More help online"), subtitle: String(localized: "Step by step, on the PancakeNotch website.")) {
            Button { openURL(HelpLinks.url(topic)) } label: {
                Label(String(localized: "Read More"), systemImage: "arrow.up.right")
                    .labelStyle(TrailingIconLabelStyle())
            }
        }
    }
}

/// A small white tick: this part is fine.
private struct StatusCheck: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.app(size: 11, weight: .bold))
            .foregroundStyle(Color.black)
            .frame(width: 22, height: 22)
            .background(Color.white, in: .circle)
            .accessibilityLabel(Text("OK"))
    }
}

/// Shared wording for when updates were last checked.
enum UpdatesText {
    static func lastCheck(_ date: Date?, automatic: Bool) -> String {
        let schedule = automatic
            ? String(localized: "It checks once a day.")
            : String(localized: "Automatic checks are off.")
        guard let date else { return String(localized: "Not checked yet. \(schedule)") }
        let when = date.formatted(.relative(presentation: .named))
        return String(localized: "Last checked \(when). \(schedule)")
    }
}
