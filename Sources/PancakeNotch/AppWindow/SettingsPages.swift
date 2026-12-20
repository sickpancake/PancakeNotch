import AppKit
import ModuleShelf
import NotchCore
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var preferences: Preferences
    let updates: Updates
    var motion: MotionSettings = .shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var needsApproval = LaunchAtLogin.needsApproval
    @State private var launchError: String?

    var body: some View {
        AppPage(
            title: String(localized: "General"),
            subtitle: String(localized: "How PancakeNotch starts, where you find it, how it moves and how it updates.")
        ) {
            SettingsCard(header: String(localized: "Startup"), footer: footer) {
                SettingsRow(
                    title: String(localized: "Launch at login"),
                    subtitle: String(localized: "Start PancakeNotch automatically when you log in.")
                ) {
                    Toggle(String(localized: "Launch at login"), isOn: $launchAtLogin)
                        .labelsHidden()
                }
                .searchTarget("general.launchAtLogin")
                if needsApproval {
                    SettingsRow(
                        title: String(localized: "Waiting for your approval"),
                        subtitle: String(localized: "Allow PancakeNotch in Login Items to finish turning this on.")
                    ) {
                        Button(String(localized: "Open Login Items")) { LaunchAtLogin.openSystemSettings() }
                    }
                }
                SettingsRow(
                    title: String(localized: "Show menu bar icon"),
                    subtitle: String(localized: "Open this window, turn the notch on or off, or quit.")
                ) {
                    Toggle(String(localized: "Show menu bar icon"), isOn: $preferences.showMenuBarIcon)
                        .labelsHidden()
                }
                .searchTarget("general.menuBarIcon")
            }
            .onChange(of: launchAtLogin) { _, enabled in
                guard enabled != LaunchAtLogin.isEnabled else { return }
                launchError = LaunchAtLogin.apply(enabled)
                launchAtLogin = LaunchAtLogin.isEnabled
                needsApproval = LaunchAtLogin.needsApproval
            }
            // Approved or turned off in System Settings meanwhile: show what's true now.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                launchAtLogin = LaunchAtLogin.isEnabled
                needsApproval = LaunchAtLogin.needsApproval
            }

            MotionCard(motion: motion)

            UpdatesCard(updates: updates)
                .searchTarget("general.updates", cornerRadius: 24, inset: -8)
        }
    }

    /// A launch-at-login problem, or how to get back here without the menu bar icon.
    private var footer: String? {
        if let launchError { return launchError }
        if !preferences.showMenuBarIcon {
            return String(localized: "To come back here, open PancakeNotch again from your Applications folder.")
        }
        return nil
    }
}

/// PancakeNotch's own Reduce motion switch. While the Mac's switch is on, motion is reduced anyway: the
/// switch shows on, can't be changed here, and a row says where to change it.
struct MotionCard: View {
    let motion: MotionSettings

    var body: some View {
        SettingsCard(header: String(localized: "Motion")) {
            SettingsRow(
                title: String(localized: "Reduce motion"),
                subtitle: String(localized: "Fades instead of springs, slides, wiggles and bouncing sound bars, in the notch and in this window.")
            ) {
                Toggle(String(localized: "Reduce motion"), isOn: Binding(
                    get: { motion.reducesMotion },
                    set: { motion.switchClicked(toReduce: $0) }
                ))
                .labelsHidden()
                .disabled(motion.macReducesMotion)
                .help(motion.macReducesMotion
                    ? Text("On because Reduce motion is on for your Mac.")
                    : Text("Turn calmer motion on or off for PancakeNotch."))
            }
            .searchTarget("general.reduceMotion")
            if motion.macReducesMotion {
                SettingsRow(
                    title: String(localized: "On for your whole Mac"),
                    subtitle: String(localized: "Reduce motion is on in your Mac's Accessibility settings, so PancakeNotch follows it everywhere. Turn it off there to choose here.")
                ) {
                    Button { HelpLinks.openDisplayAccessibilitySettings() } label: {
                        Label(String(localized: "Open Accessibility"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: motion.macReducesMotion)
    }
}

/// Sparkle's switch and "Check Now" in released builds; builds made on a Mac say they don't update.
struct UpdatesCard: View {
    @Bindable var updates: Updates
    @Environment(\.openURL) private var openURL

    var body: some View {
        if updates.isAvailable {
            SettingsCard(
                header: String(localized: "Updates"),
                footer: String(localized: "Checking asks GitHub whether there's a newer version. Nothing about you or this Mac is sent.")
            ) {
                SettingsRow(
                    title: String(localized: "Check for updates automatically"),
                    subtitle: String(localized: "Once a day. It asks you before installing anything.")
                ) {
                    Toggle(String(localized: "Check for updates automatically"), isOn: $updates.automaticallyChecks)
                        .labelsHidden()
                }
                if let version = updates.pendingVersion {
                    SettingsRow(
                        title: String(localized: "Version \(version) is ready"),
                        subtitle: String(localized: "See what's new, then choose whether to install it.")
                    ) {
                        Button(String(localized: "Take a Look")) { updates.checkNow() }
                            .buttonStyle(ProminentPillButtonStyle())
                    }
                } else {
                    SettingsRow(
                        title: String(localized: "Check for updates now"),
                        subtitle: UpdatesText.lastCheck(updates.lastCheck, automatic: updates.automaticallyChecks)
                    ) {
                        Button(String(localized: "Check Now")) { updates.checkNow() }
                            .disabled(!updates.canCheck)
                    }
                }
            }
        } else {
            SettingsCard(header: String(localized: "Updates")) {
                SettingsRow(
                    title: String(localized: "This copy can't check for updates"),
                    subtitle: String(localized: "It was built on this Mac. Released versions from the website check for updates and ask before installing.")
                ) {
                    Button { openURL(HelpLinks.website) } label: {
                        Label(String(localized: "Open Website"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
            }
        }
    }
}

struct NotchSettingsView: View {
    let context: AppContext
    /// Goes to the Modules page (order and favorites live there).
    let openModules: () -> Void

    private var preferences: Preferences { context.preferences }

    /// The practice modules matching the user's switches, so the stage shows their notch.
    private var practice: Set<PracticeKind> {
        var kinds: Set<PracticeKind> = []
        if context.nowPlayingSettings.isEnabled { kinds.insert(.nowPlaying) }
        if context.shelfSettings.isEnabled { kinds.insert(.shelf) }
        if context.agentsSettings.agentsEnabled { kinds.insert(.agents) }
        if context.agentsSettings.usageEnabled { kinds.insert(.aiUsage) }
        if context.timerSettings.isEnabled { kinds.insert(.timer) }
        return kinds
    }

    var body: some View {
        @Bindable var preferences = context.preferences
        @Bindable var arrangement = context.arrangement
        @Bindable var home = context.home
        AppPage(
            title: String(localized: "Notch"),
            subtitle: String(localized: "How the notch looks and reacts to your pointer. Try your changes right here.")
        ) {
            NotchStage(behavior: preferences.notchBehavior, arrangement: context.arrangement, practice: practice, badge: .practice)
                .background(Color.black)
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(LinearGradient(
                            colors: [AppPalette.hairlineStrong, AppPalette.hairline],
                            startPoint: .top,
                            endPoint: .bottom
                        ))
                }

            ThemeCard()

            if NSScreen.notchScreen?.notchGeometry == nil {
                SettingsCard(header: String(localized: "Screens without a notch")) {
                    SettingsRow(
                        title: String(localized: "Show the virtual notch"),
                        subtitle: virtualNotchHint(preferences.virtualNotchVisibility)
                    ) {
                        MonochromeSegmented(
                            title: String(localized: "Show the virtual notch"),
                            options: [
                                (.visible, String(localized: "Always")),
                                (.hover, String(localized: "On hover")),
                            ],
                            selection: $preferences.virtualNotchVisibility
                        )
                    }
                    .searchTarget("notch.virtualNotch")
                }
            }

            SettingsCard(header: String(localized: "Opening and closing")) {
                SettingsRow(
                    title: String(localized: "Open on click only"),
                    subtitle: String(localized: "Hovering won't open the notch. Click to open it. Your shortcut and file drags still work.")
                ) {
                    Toggle(String(localized: "Open on click only"), isOn: $preferences.openOnClickOnly)
                        .labelsHidden()
                }
                .searchTarget("notch.clickOnly")
                DelayRow(
                    title: String(localized: "Open after hovering for"),
                    subtitle: String(localized: "How long the pointer rests on the notch before it opens."),
                    value: $preferences.openDelayMilliseconds,
                    range: 0...1000,
                    recommended: Preferences.defaultOpenDelay
                )
                .searchTarget("notch.openDelay")
                .disabled(preferences.openOnClickOnly)
                .opacity(preferences.openOnClickOnly ? 0.4 : 1)
                DelayRow(
                    title: String(localized: "Close after leaving for"),
                    subtitle: String(localized: "How long the notch stays open after the pointer leaves."),
                    value: $preferences.closeDelayMilliseconds,
                    range: 100...1500,
                    recommended: Preferences.defaultCloseDelay
                )
                .searchTarget("notch.closeDelay")
            }

            SettingsCard(
                header: String(localized: "Moving between modules"),
                footer: String(localized: "A two-finger swipe sideways on the open notch, or ← and →, moves along the bar one button at a time, in its order, then on through the modules without a tab.")
            ) {
                SettingsRow(
                    title: String(localized: "In the open notch, show"),
                    subtitle: navigationHint(arrangement.navigation)
                ) {
                    MonochromeSegmented(
                        title: String(localized: "In the open notch, show"),
                        options: [
                            (.tabsAndMenu, String(localized: "Home and tabs")),
                            (.tabs, String(localized: "Tabs")),
                            (.menu, String(localized: "Home", comment: "Notch settings: only the Home button, no tabs")),
                        ],
                        selection: $arrangement.navigation
                    )
                }
                .searchTarget("notch.navigation")
                SettingsRow(
                    title: String(localized: "Library"),
                    subtitle: librarySideHint(arrangement.librarySide, navigation: arrangement.navigation)
                ) {
                    MonochromeSegmented(
                        title: String(localized: "Library"),
                        options: arrangement.navigation == .tabs
                            ? [(.left, String(localized: "Before the tabs")), (.right, String(localized: "After the tabs"))]
                            : [(.left, String(localized: "Left of Home")), (.right, String(localized: "Right of Home"))],
                        selection: $arrangement.librarySide
                    )
                }
                .searchTarget("notch.library")
                SettingsRow(
                    title: String(localized: "When the notch opens, show"),
                    subtitle: openingHint(home.opening, homeIsOff: arrangement.navigation == .tabs)
                ) {
                    MonochromeSegmented(
                        title: String(localized: "When the notch opens, show"),
                        options: HomeOpening.allCases.map { ($0, $0.title) },
                        selection: $home.opening
                    )
                    .disabled(arrangement.navigation == .tabs)
                    .opacity(arrangement.navigation == .tabs ? 0.4 : 1)
                }
                .searchTarget("notch.opening")
                SettingsRow(
                    title: String(localized: "Order and favorites"),
                    subtitle: String(localized: "Which modules come first, which are tabs, and which are on.")
                ) {
                    Button(String(localized: "Open Modules"), action: openModules)
                }
                .searchTarget("notch.order")
            }

            SettingsCard(header: String(localized: "Full screen"), footer: fullScreenFooter) {
                SettingsRow(
                    title: String(localized: "Hide the notch in full screen"),
                    subtitle: fullScreenHint(preferences.fullScreenHiding)
                ) {
                    MonochromeSegmented(
                        title: String(localized: "Hide the notch in full screen"),
                        options: [
                            (.whileWatching, String(localized: "While watching")),
                            (.always, String(localized: "Always")),
                            (.never, String(localized: "Never")),
                        ],
                        selection: $preferences.fullScreenHiding
                    )
                }
                .searchTarget("notch.fullScreen")
                HiddenAppsRows()
            }

            SettingsCard(header: String(localized: "Feedback")) {
                SettingsRow(
                    title: String(localized: "Feel a light tap when the notch opens"),
                    subtitle: String(localized: "On Force Touch trackpads, like a soft click under your finger.")
                ) {
                    Toggle(String(localized: "Feel a light tap when the notch opens"), isOn: $preferences.hapticOnOpen)
                        .labelsHidden()
                }
                .searchTarget("notch.haptic")
            }
        }
    }
}

/// Apps (games, say) that hide the notch completely while they're full screen, shortcut included
/// (ADR-0030). Picked from the Applications folder.
private struct HiddenAppsRows: View {
    @State private var bundleIDs = NotchSettings.appsHiddenInFullScreen.sorted()

    var body: some View {
        SettingsRow(
            title: String(localized: "Always hide for these apps"),
            subtitle: String(localized: "While one of them is full screen, the notch is fully hidden, even from your shortcut. Handy for games.")
        ) {
            Button(String(localized: "Add App…"), action: addApp)
        }
        .searchTarget("notch.hiddenApps")
        ForEach(bundleIDs, id: \.self) { bundleID in
            HiddenAppRow(bundleID: bundleID) { remove(bundleID) }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose apps that should hide the notch completely while they're full screen.")
        guard panel.runModal() == .OK else { return }
        let added = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        save(Set(bundleIDs).union(added))
    }

    private func remove(_ bundleID: String) {
        save(Set(bundleIDs).subtracting([bundleID]))
    }

    private func save(_ apps: Set<String>) {
        NotchSettings.appsHiddenInFullScreen = apps
        bundleIDs = apps.sorted()
    }
}

/// One app on the hide list: its icon and name, and a way to take it off.
private struct HiddenAppRow: View {
    let bundleID: String
    let remove: () -> Void

    private var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    private var name: String {
        guard let appURL else { return bundleID }
        return FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let appURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                        .resizable()
                        .grayscale(1) // Monochrome: album art is the only colour (ADR-0029).
                } else {
                    Image(systemName: "app.dashed")
                        .font(.app(size: 16))
                        .foregroundStyle(AppPalette.secondaryText)
                }
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
            Text(name)
                .font(.app(size: 13.5, weight: .medium))
            Spacer(minLength: 8)
            Button(String(localized: "Remove"), action: remove)
                .accessibilityLabel(Text("Remove \(name)"))
        }
        .settingsRowPadding()
    }
}

extension NotchSettingsView {
    /// While it's hidden, the keyboard shortcut is the way in, except over the apps on the hide list.
    private var fullScreenFooter: String? {
        guard preferences.fullScreenHiding != .never else { return nil }
        return context.shortcuts.shortcut == nil
            ? String(localized: "Set a shortcut on the Keyboard page to open the notch while it's hidden.")
            : String(localized: "Your keyboard shortcut still opens the notch while it's hidden, except while one of the apps above is full screen.")
    }
}

private func virtualNotchHint(_ visibility: VirtualNotchVisibility) -> String {
    switch visibility {
    case .visible:
        String(localized: "A black pill stays at the top center, like a notch.")
    case .hover:
        String(localized: "The menu bar stays clear. Touch the screen's top edge to bring the notch in.")
    }
}

private func fullScreenHint(_ hiding: FullScreenHiding) -> String {
    switch hiding {
    case .whileWatching:
        String(localized: "Hidden while a full-screen video plays and you're not moving the pointer. Move it and the notch is back.")
    case .always:
        String(localized: "Hidden whenever an app fills the screen, like a video or a game.")
    case .never:
        String(localized: "Works as usual in full-screen apps.")
    }
}

private func navigationHint(_ navigation: NotchNavigation) -> String {
    switch navigation {
    case .tabsAndMenu:
        String(localized: "The Library and Home, then a tab for each favorite that fits.")
    case .tabs:
        String(localized: "A tab for every module that fits, and the Library. No Home.")
    case .menu:
        String(localized: "Just the module's name: click it for Home. The Library is beside it.")
    }
}

/// Where the Library's button sits, and which way to swipe for it (ADR-0045).
private func librarySideHint(_ side: LibrarySide, navigation: NotchNavigation) -> String {
    switch (side, navigation) {
    case (.left, .tabs):
        String(localized: "Every module, with a search. Its button comes before the tabs.")
    case (.right, .tabs):
        String(localized: "Every module, with a search. Its button comes after the tabs.")
    case (.left, _):
        String(localized: "Every module, with a search. Swipe right on Home to get there, or click its button.")
    case (.right, _):
        String(localized: "Every module, with a search. Swipe left on Home to get there, or click its button.")
    }
}

private func openingHint(_ opening: HomeOpening, homeIsOff: Bool) -> String {
    if homeIsOff { return String(localized: "Home needs Home and tabs, or Home, above.") }
    return switch opening {
    case .lastModule:
        String(localized: "The module you used last. Something that needs you still comes first.")
    case .home:
        String(localized: "Your widgets. Something that needs you still comes first.")
    }
}

private struct DelayRow: View {
    let title: String
    let subtitle: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// The default; a way back to it shows once the value moves away.
    let recommended: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                SettingsRowLabel(title: title, subtitle: subtitle)
                HStack(spacing: 8) {
                    if value != recommended {
                        Button(String(localized: "Reset")) {
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { value = recommended }
                        }
                        .buttonStyle(.plain)
                        .font(.app(size: 12.5, weight: .medium))
                        .foregroundStyle(AppPalette.secondaryText)
                        .help(Text("Back to the recommended \(Int(recommended)) ms"))
                        .accessibilityLabel(Text("Reset \(title)"))
                        .accessibilityHint(Text("Goes back to the recommended \(Int(recommended)) milliseconds."))
                        .transition(.opacity)
                    }
                    valuePill
                }
                .animation(.easeInOut(duration: 0.15), value: value == recommended)
            }
            MonochromeSlider(
                value: $value,
                range: range,
                accessibilityLabel: title,
                accessibilityValue: label
            )
        }
        .padding(.bottom, 4)
        .settingsRowPadding()
    }

    private var valuePill: some View {
        Text(label)
            .font(.app(size: 13, weight: .semibold))
            .monospacedDigit()
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(AppPalette.hover, in: Capsule())
            .overlay(PillOutline(color: AppPalette.hairline))
            .accessibilityHidden(true)
    }

    private var label: String {
        String(localized: "\(Int(value)) ms")
    }
}

struct KeyboardSettingsView: View {
    let context: AppContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hints: [ShortcutTarget: String] = [:]

    private var shortcuts: ShortcutController { context.shortcuts }

    private var activeModuleIDs: [String] {
        context.arrangement.order.filter {
            ModuleArrangement.knownModules.contains($0) && context.isEnabled($0)
        }
    }

    private func hintBinding(for target: ShortcutTarget) -> Binding<String?> {
        Binding(
            get: { hints[target] },
            set: { hints[target] = $0 }
        )
    }

    var body: some View {
        AppPage(
            title: String(localized: "Keyboard"),
            subtitle: String(localized: "Your shortcuts for the notch and its modules, plus the keys in the Shelf and this window.")
        ) {
            SettingsCard(
                header: String(localized: "Shortcuts"),
                footer: String(localized: "Click a button on the right, then press the keys you want. Esc cancels, Delete clears.")
            ) {
                SettingsRow(
                    title: String(localized: "Open and close the notch"),
                    subtitle: hints[.toggleNotch]
                        ?? shortcuts.errorMessage(for: .toggleNotch)
                        ?? String(localized: "Shows or hides the notch, wherever you are.")
                ) {
                    ShortcutRecorder(
                        controller: shortcuts,
                        target: .toggleNotch,
                        accessibilityLabel: String(localized: "Open and close the notch shortcut"),
                        hint: hintBinding(for: .toggleNotch)
                    )
                }
                .searchTarget("keyboard.notch")
            }

            SettingsCard(
                header: String(localized: "Jump to a module"),
                footer: String(localized: "Opens the notch straight on that module, switches to it if another page is open, or closes it if you’re already there. Turned-off modules keep their shortcuts until you turn them back on.")
            ) {
                if activeModuleIDs.isEmpty {
                    Text("Turn on a module on the Modules page to set a shortcut for it.")
                        .font(.app(size: 13))
                        .foregroundStyle(AppPalette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .settingsRowPadding()
                } else {
                    ForEach(activeModuleIDs, id: \.self) { moduleID in
                        moduleShortcutRow(for: moduleID)
                            .transition(.opacity)
                    }
                }
            }
            .searchTarget("keyboard.modules")
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: activeModuleIDs)

            SettingsCard(
                header: String(localized: "In the Shelf"),
                footer: String(localized: "These work after you click inside the open notch.")
            ) {
                SettingsRow(
                    title: String(localized: "Preview or edit the selected item"),
                    subtitle: String(localized: "A big preview, or an editor for notes and links. Space works too.")
                ) {
                    KeyCombo(keys: [String(localized: "Return", comment: "Key name, as printed on the keyboard")])
                }
                .searchTarget("keyboard.shelfPreview")
                SettingsRow(
                    title: String(localized: "Open files in their default apps"),
                    subtitle: String(localized: "Opens the selected files or the file you’re previewing.")
                ) {
                    KeyCombo(keys: ["⌘", "O"])
                }
                .searchTarget("keyboard.shelfOpen")
                SettingsRow(
                    title: String(localized: "Copy selected file paths"),
                    subtitle: String(localized: "Copies the path of each selected file, one per line.")
                ) {
                    KeyCombo(keys: ["⌥", "⌘", "C"])
                }
                .searchTarget("keyboard.shelfCopyPaths")
                SettingsRow(
                    title: String(localized: "Move the selection"),
                    subtitle: String(localized: "Hold Shift to select more than one.")
                ) {
                    KeyCombo(keys: ["←", "→"])
                }
                .searchTarget("keyboard.shelfMove")
                SettingsRow(
                    title: String(localized: "Select everything"),
                    subtitle: String(localized: "Then drag them out together, or remove them.")
                ) {
                    KeyCombo(keys: ["⌘", "A"])
                }
                .searchTarget("keyboard.shelfSelectAll")
                SettingsRow(
                    title: String(localized: "Remove from the Shelf"),
                    subtitle: String(localized: "The files themselves stay where they are.")
                ) {
                    KeyCombo(keys: [String(localized: "Delete", comment: "Key name, as printed on the keyboard")])
                }
                .searchTarget("keyboard.shelfRemove")
                SettingsRow(
                    title: String(localized: "Go back, then close"),
                    subtitle: String(localized: "Leaves an open item, then closes the notch.")
                ) {
                    KeyCombo(keys: [String(localized: "Esc", comment: "Key name, as printed on the keyboard")])
                }
                .searchTarget("keyboard.shelfBack")
            }

            SettingsCard(header: String(localized: "In this window")) {
                SettingsRow(
                    title: String(localized: "Search PancakeNotch"),
                    subtitle: searchSubtitle
                ) {
                    KeyCombo(keys: ["⌘", "K"])
                }
                .searchTarget("keyboard.search")
                SettingsRow(
                    title: String(localized: "Jump to a page"),
                    subtitle: String(localized: "Overview, Modules, Home, Learn, Statistics, General, Notch, Keyboard, Help, in sidebar order.")
                ) {
                    // There is no ⌘10, so About has none.
                    KeyCombo(keys: ["⌘", "1 – \(min(AppSection.allCases.count, 9))"])
                }
                .searchTarget("keyboard.pages")
                SettingsRow(
                    title: String(localized: "Close the window"),
                    subtitle: String(localized: "PancakeNotch keeps running in the background.")
                ) {
                    KeyCombo(keys: ["⌘", "W"])
                }
                .searchTarget("keyboard.close")
            }
        }
    }

    private func moduleShortcutRow(for moduleID: String) -> some View {
        let info = AppContext.moduleInfo(moduleID)
        let target = ShortcutTarget.module(moduleID)
        let feedback = hints[target] ?? shortcuts.errorMessage(for: target)

        return HStack(alignment: .center, spacing: 24) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: info.symbol)
                    .font(.app(size: 14, weight: .medium))
                    .foregroundStyle(AppPalette.secondaryText)
                    .frame(width: 20, height: 20, alignment: .center)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.app(size: 13.5, weight: .medium))
                        .foregroundStyle(AppPalette.primaryText)
                    if let feedback {
                        Text(feedback)
                            .font(.app(size: 12.5))
                            .foregroundStyle(AppPalette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.opacity)
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.2), value: feedback)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ShortcutRecorder(
                controller: shortcuts,
                target: target,
                accessibilityLabel: String(localized: "\(info.title) shortcut"),
                hint: hintBinding(for: target)
            )
            .fixedSize()
        }
        .settingsRowPadding()
    }
}

extension KeyboardSettingsView {
    /// What ⌘K does, or why it doesn't: a global shortcut of ⌘K is taken by macOS before this window sees it.
    var searchSubtitle: String {
        if shortcuts.usesCommandK {
            return String(localized: "One of your global shortcuts is ⌘K too, so ⌘K opens the notch. Click Search at the top of the sidebar, or pick another shortcut above.")
        }
        return String(localized: "Find any page, module, setting, lesson or Help topic, and go straight there. The search box at the top of the sidebar does the same.")
    }
}

/// A row of key caps, e.g. ⌘ W.
struct KeyCombo: View {
    let keys: [String]
    var large = false

    var body: some View {
        HStack(spacing: large ? 6 : 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Keycap(label: key, large: large)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(keys.joined(separator: " ")))
    }
}

/// One key, drawn as a small glossy key cap.
struct Keycap: View {
    let label: String
    var large = false

    var body: some View {
        let radius: CGFloat = large ? 9 : 6
        Text(label)
            .font(.app(size: large ? 20 : 12.5, weight: .semibold))
            .foregroundStyle(AppPalette.primaryText)
            .padding(.horizontal, large ? 12 : 7)
            .frame(minWidth: large ? 44 : 24, minHeight: large ? 44 : 24)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
            }
            .shadow(color: .black.opacity(0.6), radius: 0, y: large ? 2 : 1)
    }
}
