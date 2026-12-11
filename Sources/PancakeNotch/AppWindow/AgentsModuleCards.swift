import AgentsCore
import AppKit
import ModuleAgents
import SwiftUI

/// Agents on the Modules page: a practice notch with pretend threads, what it does with its switch,
/// and its settings while it's on.
struct AgentsModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void

    private let points = [
        String(localized: "Follows Claude Code and Codex from their own files, and Cursor and Devin after Connect, Devin's cloud sessions too"),
        String(localized: "A count beside the notch tells you who is working or needs you"),
        String(localized: "Allow once or Deny a request without leaving your app"),
        String(localized: "Click a thread to jump to the app it runs in"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "agents",
            practice: .agents,
            summary: String(localized: "Every AI agent thread in one list: working, needs you or done. Answer a request right from the notch."),
            points: points,
            inactiveHint: String(localized: "Turn on Agents to try it here."),
            activeHint: String(localized: "These agents are pretend. Hover or click the notch and try Allow once."),
            learnHint: String(localized: "Opens a hands-on Agents lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            AgentsSettingsRows(settings: context.agentsSettings, connector: context.connector)
        }
    }
}

/// AI Usage on the Modules page, built the same way as Agents.
struct AIUsageModuleCard: View {
    @State private var resetExampleRequest = 0
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void

    private let points = [
        String(localized: "How much of each plan limit is left, for every Claude Code and Codex account"),
        String(localized: "Tokens and API value for today, 7 days or 30 days"),
        String(localized: "A small gauge beside the notch, and a heads-up when an account is nearly out"),
        String(localized: "Connect a usage hub to see each linked account’s limits in the notch"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "aiUsage",
            practice: .aiUsage,
            resetExampleRequest: resetExampleRequest,
            summary: String(localized: "How much of your AI plans you've used, and what your tokens would cost pay-per-use."),
            points: points,
            inactiveHint: String(localized: "Turn on AI Usage to try it here."),
            activeHint: String(localized: "These accounts are pretend. Hover or click the notch and pick one."),
            learnHint: String(localized: "Opens a hands-on AI Usage lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            AIUsageSettingsRows(settings: context.agentsSettings, usage: context.usage, connector: context.connector,
                                // Closes the sheet so the pretend reset plays where you can see it.
                                showResetExample: { showsSettings = false; resetExampleRequest += 1 })
        }
    }
}

/// One of these modules in one container: its practice notch, what it does with its switch, and a
/// "Settings" dropdown that's there only while it's on.
struct ModuleCard<Settings: View>: View {
    let context: AppContext
    let moduleID: String
    let practice: PracticeKind
    var resetExampleRequest = 0
    let summary: String
    let points: [String]
    let inactiveHint: String
    let activeHint: String
    let learnHint: String
    @Binding var showsSettings: Bool
    let learn: () -> Void
    @ViewBuilder let settings: Settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let info = AppContext.moduleInfo(moduleID)
        let isOn = context.isEnabled(moduleID)
        VStack(spacing: 0) {
            NotchStage(
                behavior: context.preferences.notchBehavior,
                arrangement: context.arrangement,
                isActive: isOn,
                // The pretend threads and accounts only while the module is on.
                practice: isOn ? [practice] : [],
                inactiveHint: inactiveHint,
                activeHint: activeHint,
                badge: .practice,
                resetExampleRequest: resetExampleRequest
            )
            .background(Color.black)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16, style: .continuous))

            AppPalette.hairline.frame(height: 1)

            ModuleAbout(
                symbol: info.symbol,
                title: info.title,
                summary: summary,
                points: points,
                learnTitle: String(localized: "Try it"),
                learnHint: learnHint,
                isOn: Binding(get: { isOn }, set: { value in withAnimation(animation) { context.setEnabled(moduleID, value) } }),
                learn: learn
            )
            .padding(AppMetrics.cardInset)

            if isOn {
                AppPalette.hairline.frame(height: 1)
                ModuleSettingsButton(title: info.title, symbol: info.symbol, isPresented: $showsSettings) { settings }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .glassPanel()
    }

    private var animation: Animation {
        .easeInOut(duration: reduceMotion ? 0.15 : 0.25)
    }
}

/// Rows with hairlines between them, under a module card's "Settings" header.
struct HairlineRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        AppPalette.hairline
                            .frame(height: 1)
                            .padding(.horizontal, AppMetrics.cardInset)
                    }
                    row
                }
            }
        }
    }
}

// MARK: Agents settings

/// Agents' settings: which tools are connected, and when it pops up.
struct AgentsSettingsRows: View {
    @Bindable var settings: AgentsSettings
    let connector: AgentConnector
    @Environment(\.revealInSettings) private var reveal

    var body: some View {
        HairlineRows {
            SettingsRowLabel(
                title: String(localized: "Connect your tools"),
                subtitle: String(localized: "Without Connect, PancakeNotch follows Claude Code and Codex from their own files. Connect adds a small helper to the tool's hooks: instant alerts, and Allow once / Deny right in the notch. Cursor and Devin show up only after Connect.")
            )
            .settingsRowPadding()
            .searchTarget("agents.connect")
            ForEach(AgentTool.allCases, id: \.self) { tool in
                ConnectRow(tool: tool, connector: connector)
            }
            SettingsRowLabel(
                title: String(localized: "Cloud accounts"),
                subtitle: String(localized: "Sign in to follow the agents that run on a service's own servers. PancakeNotch only asks how they're doing; the one thing it can change is a Devin session, when you click Stop or Archive on it. A key you paste is kept in your Keychain and only ever sent to the service it's for.")
            )
            .settingsRowPadding()
            .searchTarget("agents.cloud")
            if let cloud = connector.devinCloud {
                DevinCloudRow(cloud: cloud)
            }
            if let cloud = connector.cloudAgents {
                ForEach([CloudService.cursor, .github], id: \.self) { service in
                    CloudServiceRow(service: service, cloud: cloud) { reveal?(ModulesView.cloudKeyAnchor(service)) }
                }
            }
            if let problem = connector.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.app(size: 12.5, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .settingsRowPadding()
            }
            SettingsRow(
                title: String(localized: "Name agents by"),
                subtitle: nameSubtitle
            ) {
                MonochromeSegmented(
                    title: String(localized: "Name agents by"),
                    options: AgentNameStyle.allCases.map { ($0, $0.label) },
                    selection: $settings.nameStyle
                )
            }
            .searchTarget("agents.nameBy")
            SettingsRow(
                title: String(localized: "Under the name"),
                subtitle: detailSubtitle
            ) {
                MonochromeSegmented(
                    title: String(localized: "Under the name"),
                    options: AgentDetailStyle.allCases.map { ($0, $0.label) },
                    selection: $settings.detailStyle
                )
            }
            .searchTarget("agents.underName")
            SettingsRow(
                title: String(localized: "Show agents from"),
                subtitle: String(localized: "Agents from the others are left out of the list, the closed notch and pop-ups.")
            ) {
                MonochromeChips(
                    title: String(localized: "Show agents from"),
                    options: AgentTool.allCases.map { ($0, $0.shortName) },
                    selection: shownTools
                )
            }
            .searchTarget("agents.showFrom")
            SettingsRow(
                title: String(localized: "Keep finished agents"),
                subtitle: String(localized: "How long a finished agent stays in the list after you've seen it.")
            ) {
                MonochromeSegmented(
                    title: String(localized: "Keep finished agents"),
                    options: KeepFinished.allCases.map { ($0, $0.label) },
                    selection: $settings.keepFinished
                )
            }
            .searchTarget("agents.keepFinished")
            SettingsRow(
                title: String(localized: "Show what each agent is doing"),
                subtitle: String(localized: "A line like \"Editing NotchView.swift\" under a working agent.")
            ) {
                Toggle(String(localized: "Show what each agent is doing"), isOn: $settings.showsSteps)
                    .labelsHidden()
            }
            .searchTarget("agents.steps")
            SettingsRow(
                title: String(localized: "Show subagents"),
                subtitle: String(localized: "The helpers an agent starts, behind a small button under it.")
            ) {
                Toggle(String(localized: "Show subagents"), isOn: $settings.showsSubagents)
                    .labelsHidden()
            }
            .searchTarget("agents.subagents")
            SettingsRow(
                title: String(localized: "Pop up when an agent needs you"),
                subtitle: String(localized: "A short note slides out under the notch when a request is waiting.")
            ) {
                Toggle(String(localized: "Pop up when an agent needs you"), isOn: $settings.peeksOnNeedsYou)
                    .labelsHidden()
            }
            .searchTarget("agents.peekNeedsYou")
            SettingsRow(
                title: String(localized: "Pop up when an agent finishes"),
                subtitle: String(localized: "Only after 30 seconds of work or more.")
            ) {
                Toggle(String(localized: "Pop up when an agent finishes"), isOn: $settings.peeksOnFinish)
                    .labelsHidden()
            }
            .searchTarget("agents.peekFinished")
        }
        .onAppear { connector.refresh() }
    }

    /// The tools shown, as the opposite of the hidden ones. At least one always stays on.
    private var shownTools: Binding<Set<AgentTool>> {
        Binding {
            Set(AgentTool.allCases).subtracting(settings.hiddenTools)
        } set: { shown in
            guard !shown.isEmpty else { return }
            settings.hiddenTools = Set(AgentTool.allCases).subtracting(shown)
        }
    }

    private var nameSubtitle: String {
        switch settings.nameStyle {
        case .title: String(localized: "The conversation's title from Claude Code or Codex. Its folder until it has one.")
        case .lastMessage: String(localized: "The last message you sent it. Its title until you send one.")
        case .branch: String(localized: "The git branch it works on. Its title outside a git project.")
        }
    }

    private var detailSubtitle: String {
        switch settings.detailStyle {
        case .folder: String(localized: "Its project folder. Its last message when it's named after the folder.")
        case .lastMessage: String(localized: "The last message you sent it. Its folder until you send one.")
        case .branch: String(localized: "The git branch it works on. Its folder outside a git project.")
        }
    }
}

/// One tool: whether it's on this Mac, and Connect or Disconnect.
private struct ConnectRow: View {
    let tool: AgentTool
    let connector: AgentConnector

    var body: some View {
        let state = connector.state(tool)
        HStack(spacing: 12) {
            Image(systemName: tool.symbol)
                .font(.app(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(AppPalette.selection, in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            SettingsRowLabel(title: tool.name, subtitle: subtitle(state))
            HStack(spacing: 8) {
                switch state {
                case .notFound:
                    EmptyView()
                case .notConnected:
                    Button(String(localized: "Connect")) { connector.connect(tool) }
                        .accessibilityLabel(Text("Connect \(tool.name)"))
                case .connected:
                    ConnectedBadge()
                    Button(String(localized: "Disconnect")) { connector.disconnect(tool) }
                        .accessibilityLabel(Text("Disconnect \(tool.name)"))
                }
            }
            .fixedSize()
        }
        .settingsRowPadding()
    }

    private func subtitle(_ state: AgentConnector.State) -> String? {
        switch state {
        case .notFound: String(localized: "Not on this Mac")
        case .notConnected: String(localized: "Not connected")
        case .connected:
            switch tool {
            case .codex: String(localized: "In Codex, type /hooks once and trust PancakeNotch's hooks.")
            case .devin: String(localized: "Start a new Devin session to see it. Devin skips hooks in a workspace opened in Restricted Mode.")
            case .claude, .cursor, .github: nil
            }
        }
    }
}

/// Devin's cloud sessions: they don't run on this Mac, so Connect takes a personal access token and
/// PancakeNotch asks Devin about them (issue #55). The token goes to the Keychain, never on screen again.
private struct DevinCloudRow: View {
    let cloud: DevinCloud
    /// The token being pasted; nil when not connecting.
    @State private var draft: String?
    @State private var failure: String?
    /// Disconnect was clicked once: a second click removes the token.
    @State private var confirmingDisconnect = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "cloud")
                .font(.app(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(AppPalette.selection, in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                SettingsRowLabel(title: String(localized: "Devin cloud"), subtitle: subtitle)
                if draft != nil {
                    CloudKeyField(
                        prompt: String(localized: "Personal access token (cog_…)"),
                        label: String(localized: "Devin personal access token"),
                        text: Binding(get: { draft ?? "" }, set: { if draft != nil { draft = $0 } }),
                        isEnabled: cloud.phase != .connecting,
                        submit: save,
                        cancel: cancel
                    )
                    .styled()
                }
                CloudRowLinks(title: draft != nil ? String(localized: "Make a token in Devin") : String(localized: "Tokens in Devin"),
                              page: DevinCloud.tokenPage,
                              hint: String(localized: "Opens Devin's personal access tokens page in your browser (Settings, Devin API, PATs)."),
                              topic: .agentsDevinCloud)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if draft != nil {
                    Button(String(localized: "Cancel"), action: cancel)
                    Button(String(localized: "Connect"), action: save)
                        .buttonStyle(ProminentPillButtonStyle())
                        .disabled(cloud.phase == .connecting || (draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel(Text("Connect Devin cloud"))
                } else if cloud.phase == .connected {
                    ConnectedBadge()
                    // Two clicks, like Clear Shelf: the token leaves the Keychain.
                    Button(confirmingDisconnect ? String(localized: "Disconnect?", comment: "Second click confirms disconnecting and removing the key")
                           : String(localized: "Disconnect")) {
                        if confirmingDisconnect {
                            cloud.disconnect()
                            confirmingDisconnect = false
                        } else {
                            confirmingDisconnect = true
                            AccessibilityNotification.Announcement(String(localized: "Disconnect Devin cloud? Click again to disconnect.", comment: "VoiceOver announcement after the first click arms disconnecting Devin cloud")).post()
                        }
                    }
                    .accessibilityLabel(confirmingDisconnect ? Text("Disconnect Devin cloud?") : Text("Disconnect Devin cloud"))
                    .accessibilityHint(Text(confirmingDisconnect
                        ? String(localized: "Click again to remove the token from the Keychain. Your sessions stay on Devin.")
                        : String(localized: "Removes the token from the Keychain. Your sessions stay on Devin. Asks once more first.")))
                } else {
                    Button(String(localized: "Connect…")) {
                        failure = nil
                        draft = ""
                    }
                    .accessibilityLabel(Text("Connect Devin cloud"))
                }
            }
            .fixedSize()
        }
        .animation(.easeInOut(duration: 0.2), value: draft != nil)
        .settingsRowPadding()
        .onChange(of: cloud.phase) { confirmingDisconnect = false }
    }

    private var subtitle: String {
        if cloud.phase == .connecting { return String(localized: "Checking the token with Devin…") }
        if let failure { return failure }
        if draft != nil {
            return String(localized: "Paste a personal access token from Devin. It's kept in your Keychain, and PancakeNotch only ever sends it to Devin.")
        }
        if cloud.phase == .connected {
            if let problem = cloud.problem { return problem }
            let what = String(localized: "Your Devin sessions in the cloud show up in Agents, and what they use in AI Usage. PancakeNotch asks Devin while one runs, and when you're back at your Mac.")
            guard let name = cloud.userName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return what }
            return String(localized: "Connected as \(name). \(what)", comment: "Devin cloud: the Devin account's name, then what connecting does")
        }
        if let problem = cloud.problem { return problem }
        return String(localized: "Sessions that run on Devin's servers, from the web, Slack or anywhere else. Needs a personal access token, since nothing on this Mac hears about them.")
    }

    private func cancel() {
        draft = nil
        failure = nil
        cloud.cancelConnect()
    }

    private func save() {
        guard let token = draft, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              cloud.phase != .connecting else { return }
        Task {
            if let reason = await cloud.connect(token: token) {
                failure = reason
            } else if cloud.phase == .connected {
                // Nil is also a connect that was cancelled: only one that connected closes the form.
                draft = nil
                failure = nil
            }
        }
    }
}

private struct ConnectedBadge: View {
    var body: some View {
        Label(String(localized: "Connected"), systemImage: "checkmark")
            .font(.app(size: 12, weight: .semibold))
            .foregroundStyle(AppPalette.primaryText)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(AppPalette.hover, in: Capsule())
            .overlay(PillOutline(color: AppPalette.hairline))
    }
}

// MARK: AI Usage settings

/// AI Usage's settings: the accounts it found, adding a folder, what the closed notch shows, and the
/// near-limit warning.
struct AIUsageSettingsRows: View {
    @Bindable var settings: AgentsSettings
    let usage: UsageCenter
    let connector: AgentConnector
    var showResetExample: (() -> Void)?
    /// Why the last folder wasn't added.
    @State private var addProblem: String?

    var body: some View {
        HairlineRows {
            if usage.accounts.isEmpty {
                SettingsRowLabel(
                    title: String(localized: "No accounts found on this Mac"),
                    subtitle: String(localized: "They show up once Claude Code or Codex has been used on this Mac. If yours live somewhere else, add the folder below.")
                )
                .settingsRowPadding()
            }
            ForEach(usage.accounts) { account in
                AccountRow(account: account, isAdded: isAdded(account), rename: { rename(account, to: $0) }, remove: { remove(account) })
            }
            SettingsRow(
                title: String(localized: "Add an account folder"),
                subtitle: addProblem ?? String(localized: "For a Claude Code or Codex folder PancakeNotch didn't find, like .claude-work.")
            ) {
                Button(String(localized: "Add Account Folder…"), action: addFolder)
            }
            .searchTarget("aiUsage.addFolder")
            if let hubs = usage.hubs {
                UsageHubSettings(hubs: hubs)
                    .onAppear { hubs.refreshAll() }
            }
            SettingsRow(
                title: String(localized: "Beside the closed notch"),
                subtitle: earModeSubtitle
            ) {
                MonochromeSegmented(
                    title: String(localized: "Beside the closed notch"),
                    options: UsageEarMode.allCases.map { ($0, $0.label) },
                    selection: $settings.earMode
                )
            }
            .searchTarget("aiUsage.ears")
            SettingsRow(
                title: String(localized: "Account"),
                subtitle: String(localized: "Which account the closed notch and the close-to-limit pop-up follow.")
            ) {
                Menu {
                    Button(String(localized: "Closest to its limit")) { settings.earAccount = .all }
                    ForEach(usage.accounts) { account in
                        Button(accountLabel(account)) { settings.earAccount = .account(account.id) }
                    }
                } label: {
                    Text(earAccountLabel)
                }
                .menuStyle(.button)
                .buttonStyle(PillButtonStyle())
                .accessibilityLabel(Text("Account: \(earAccountLabel)"))
            }
            .searchTarget("aiUsage.account")
            .disabled(settings.earMode == .never && !settings.warnsNearLimit)
            SettingsRow(
                title: String(localized: "Limit"),
                subtitle: String(localized: "Session is the 5-hour limit. Closest is whichever has less left.")
            ) {
                MonochromeSegmented(
                    title: String(localized: "Limit"),
                    options: UsageEarLimit.allCases.map { ($0, $0.label) },
                    selection: $settings.earLimit
                )
            }
            .searchTarget("aiUsage.limit")
            .disabled(settings.earMode == .never && !settings.warnsNearLimit)
            SettingsRow(
                title: String(localized: "Pop up when an account is close to its limit"),
                subtitle: String(localized: "Once, under 10% left, for the account and limit above.")
            ) {
                Toggle(String(localized: "Pop up when an account is close to its limit"), isOn: $settings.warnsNearLimit)
                    .labelsHidden()
            }
            .searchTarget("aiUsage.warn")
            SettingsRow(
                title: String(localized: "Pop up when a limit resets"),
                subtitle: String(localized: "For any account and limit you used. A short strip shows the account, plan and what reset, even over full-screen apps. Recent resets catch up within 30 minutes.")
            ) {
                HStack(spacing: 12) {
                    if let showResetExample {
                        Button(String(localized: "Show example"), action: showResetExample)
                            .buttonStyle(PillButtonStyle())
                            .disabled(!settings.usageEnabled)
                            .help(String(localized: "Closes the settings and plays a pretend reset in the practice notch."))
                    }
                    Toggle(String(localized: "Pop up when a limit resets"), isOn: $settings.peeksOnReset)
                        .labelsHidden()
                }
            }
            .searchTarget("aiUsage.reset")
            Label(String(localized: "Local history stores token counts and model names on this Mac. Connected hubs are asked for linked accounts and quotas using the credentials you supply."), systemImage: "lock")
                .font(.app(size: 12.5))
                .foregroundStyle(AppPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsRowPadding()
        }
    }

    private var earModeSubtitle: String {
        switch settings.earMode {
        case .never: String(localized: "AI Usage shows only when you open the notch.")
        case .nearLimit: String(localized: "A small gauge while the account below has under 10% left.")
        case .always: String(localized: "A small gauge with what's left of the account below, all the time.")
        }
    }

    /// "Claude · Work", with emails half hidden.
    private func accountLabel(_ account: AgentAccount) -> String {
        account.isDefaultName ? account.name : "\(account.tool.shortName) · \(EmailPrivacy.masked(account.name))"
    }

    private var earAccountLabel: String {
        if case .account(let id) = settings.earAccount, let account = usage.accounts.first(where: { $0.id == id }) {
            return accountLabel(account)
        }
        return String(localized: "Closest to its limit")
    }

    private func rename(_ account: AgentAccount, to name: String) {
        settings.setNickname(name, for: account.id)
        usage.renamed()
    }

    /// Whether the user added this folder (then they can take it away again).
    private func isAdded(_ account: AgentAccount) -> Bool {
        settings.addedFolders.contains { Self.standardized($0) == account.folder.standardizedFileURL.path }
    }

    private func remove(_ account: AgentAccount) {
        settings.addedFolders.removeAll { Self.standardized($0) == account.folder.standardizedFileURL.path }
        usage.refreshAccounts()
        connector.refresh()
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        // The folders are hidden ones (.claude-work).
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose a Claude Code or Codex folder, like .claude-work or .codex.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.standardizedFileURL.path
        if AgentsDetection.tool(ofFolder: url) == nil {
            addProblem = String(localized: "That folder isn't a Claude Code or Codex folder.")
        } else if usage.accounts.contains(where: { $0.folder.standardizedFileURL.path == path }) {
            addProblem = String(localized: "That folder is already in your list.")
        } else {
            addProblem = nil
            settings.addedFolders.append(path)
            usage.refreshAccounts()
            connector.refresh()
        }
    }

    private static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
    }
}

/// One account: initials, its name (changeable) and what PancakeNotch knows about it.
private struct AccountRow: View {
    let account: AgentAccount
    let isAdded: Bool
    let rename: (String) -> Void
    let remove: () -> Void
    /// The name being typed; nil when not renaming.
    @State private var draft: String?
    /// The email shows in full after a click on it.
    @State private var revealsEmail = false
    @FocusState private var isTyping: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(account.initials)
                .font(.app(size: 12, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(AppPalette.selection, in: .circle)
                .overlay(Circle().strokeBorder(AppPalette.hairline))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if draft != nil {
                    TextField(account.name, text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                        .textFieldStyle(.plain)
                        .font(.app(size: 13.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(AppPalette.hover, in: .rect(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AppPalette.hairlineStrong))
                        .focused($isTyping)
                        .onAppear { isTyping = true }
                        .onSubmit(save)
                        .onExitCommand { draft = nil }
                        .accessibilityLabel(Text("Name for \(EmailPrivacy.masked(account.name))"))
                } else {
                    PrivateText(account.name, revealed: revealsEmail) { revealsEmail.toggle() }
                        .font(.app(size: 13.5, weight: .medium))
                    HStack(spacing: 0) {
                        if let email = account.email, email != account.name {
                            PrivateText(email, revealed: revealsEmail) { revealsEmail.toggle() }
                            if !account.isDefaultName { Text(verbatim: " · ") }
                        }
                        if !account.isDefaultName { Text(details) }
                    }
                    .font(.app(size: 12.5))
                    .foregroundStyle(AppPalette.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if draft != nil {
                    Button(String(localized: "Cancel")) { draft = nil }
                    Button(String(localized: "Save"), action: save)
                        .buttonStyle(ProminentPillButtonStyle())
                } else {
                    Button(String(localized: "Rename")) { draft = account.name }
                    .accessibilityLabel(Text("Rename \(EmailPrivacy.masked(account.name))"))
                    if isAdded {
                        Button(String(localized: "Remove"), action: remove)
                            .accessibilityLabel(Text("Remove \(EmailPrivacy.masked(account.name))"))
                            .accessibilityHint(Text("Takes this folder off the list. The folder itself stays."))
                    }
                }
            }
            .fixedSize()
        }
        .settingsRowPadding()
    }

    /// "Pro · Claude Code", after the email when the account has been renamed.
    private var details: String {
        [account.plan, account.tool.name]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// Empty text restores the provider, tier and optional account number.
    private func save() {
        guard let draft else { return }
        if draft != account.name { rename(draft) }
        self.draft = nil
    }
}

/// Grok Build's cloud agents (with a key) or GitHub's coding agent (with a token, or through the GitHub
/// CLI and its sign-in, which Use gh tries once) (issue #55).
private struct CloudServiceRow: View {
    let service: CloudService
    let cloud: CloudAgents
    let revealKey: () -> Void
    /// The key being pasted; nil when not connecting with one.
    @State private var draft: String?
    /// Disconnect was clicked once: a second click removes the key.
    @State private var confirmingDisconnect = false

    var body: some View {
        let state = cloud.state(service)
        let usesKey = cloud.keyed.contains(service)
        // Grok Build has no command-line tool that lists its cloud agents: a key is the only way.
        let needsKey = service == .cursor
        HStack(spacing: 12) {
            Image(systemName: service.symbol)
                .font(.app(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(AppPalette.selection, in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                SettingsRowLabel(title: service.name, subtitle: subtitle(state, usesKey: usesKey))
                if draft != nil, service.keyPage != nil {
                    CloudKeyField(
                        prompt: service == .cursor ? String(localized: "Grok Build API key (crsr_…)") : String(localized: "Fine-grained token (github_pat_…)"),
                        label: String(localized: "\(service.name) key"),
                        text: Binding(get: { draft ?? "" }, set: { if draft != nil { draft = $0 } }),
                        isEnabled: state != .checking,
                        submit: save,
                        cancel: cancel
                    )
                    .styled()
                    .id(ModulesView.cloudKeyAnchor(service))
                    .onAppear(perform: revealKey)
                }
                let link = link(state, usesKey: usesKey)
                CloudRowLinks(title: link.title, page: link.page, hint: link.hint, topic: (service == .github && state != .off && !usesKey) ? .agentsCloud : .agentsCloudKeys)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if draft != nil {
                    Button(String(localized: "Cancel"), action: cancel)
                    Button(String(localized: "Connect"), action: save)
                        .buttonStyle(ProminentPillButtonStyle())
                        .disabled(state == .checking || (draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel(Text("Connect \(service.name)"))
                } else {
                    switch state {
                    case .on:
                        ConnectedBadge()
                        offButton(usesKey: usesKey)
                    case .unavailable:
                        Button(String(localized: "Try Again")) { Task { await cloud.turnOn(service) } }
                            .accessibilityLabel(Text("Try \(service.name) again"))
                        offButton(usesKey: usesKey)
                    case .off, .checking:
                        if !needsKey {
                            let turnOn = Button(cloud.problems[service] != nil ? String(localized: "Try Again") : service == .github ? String(localized: "Use gh") : String(localized: "Turn On")) {
                                Task { await cloud.turnOn(service) }
                            }
                            .disabled(state == .checking)
                            .accessibilityLabel(Text("Turn on \(service.name) with its command-line tool"))
                            if service == .github {
                                turnOn.help(Text("Follows Copilot through the GitHub CLI and its sign-in, without a token"))
                            } else {
                                turnOn
                            }
                        }
                        if service.takesKey {
                            Button(String(localized: "Connect…")) { draft = "" }
                                .disabled(state == .checking)
                                .accessibilityLabel(Text("Connect \(service.name) with a key"))
                        }
                    }
                }
            }
            .fixedSize()
        }
        .animation(.easeInOut(duration: 0.2), value: state)
        .animation(.easeInOut(duration: 0.2), value: draft != nil)
        .settingsRowPadding()
        .onChange(of: state) { confirmingDisconnect = false }
    }

    /// "Disconnect" removes a key; "Turn Off" only stops using the command-line tool.
    @ViewBuilder
    private func offButton(usesKey: Bool) -> some View {
        if usesKey {
            // Two clicks, like Clear Shelf: the key leaves the Keychain.
            Button(confirmingDisconnect ? String(localized: "Disconnect?", comment: "Second click confirms disconnecting and removing the key")
                   : String(localized: "Disconnect")) {
                if confirmingDisconnect {
                    cloud.turnOff(service)
                    confirmingDisconnect = false
                } else {
                    confirmingDisconnect = true
                    AccessibilityNotification.Announcement(String(localized: "Disconnect \(service.name)? Click again to disconnect.", comment: "VoiceOver announcement after the first click arms disconnecting a cloud account")).post()
                }
            }
            .accessibilityLabel(confirmingDisconnect ? Text("Disconnect \(service.name)?") : Text("Disconnect \(service.name)"))
            .accessibilityHint(Text(confirmingDisconnect
                ? String(localized: "Click again to remove the key from the Keychain. Your agents stay on the service.")
                : String(localized: "Removes the key from the Keychain. Your agents stay on the service. Asks once more first.")))
        } else {
            Button(String(localized: "Turn Off")) { cloud.turnOff(service) }
                .accessibilityLabel(Text("Turn off \(service.name)"))
        }
    }

    private func cancel() {
        draft = nil
        cloud.cancelConnect(service)
    }

    private func save() {
        guard let key = draft, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              cloud.state(service) != .checking else { return }
        Task {
            // Nil is also a connect that was cancelled: only one that connected closes the form.
            if await cloud.connect(service, key: key) == nil, cloud.keyed.contains(service) {
                draft = nil
            }
        }
    }

    private func subtitle(_ state: CloudAgents.State, usesKey: Bool) -> String {
        if state == .checking {
            return String(localized: "Asking \(service.toolName)…", comment: "A cloud account in Settings: checking the sign-in with the service")
        }
        if let problem = cloud.problems[service] { return problem }
        if draft != nil {
            return service == .cursor
                ? String(localized: "Paste an API key from Grok's dashboard (API Keys). It's kept in your Keychain, and PancakeNotch only ever sends it to Grok Build's API, which is still at api.cursor.com.")
                : String(localized: "Paste a fine-grained token. On GitHub, pick the repositories, then under Repository permissions (not Account) add \"Agent tasks\" and leave it Read-only. It's kept in your Keychain, and PancakeNotch only ever sends it to GitHub.")
        }
        switch (service, state == .off) {
        case (.cursor, true):
            return String(localized: "Agents you start in Grok Build (it was Cursor), on the web or from Slack that run on its servers. Needs an API key, since nothing on this Mac hears about them.")
        case (.github, false) where usesKey && cloud.listed[.github] == 0:
            return String(localized: "Connected, but GitHub lists no Copilot tasks for this token. Check that it can read \"Agent tasks\" on the repository Copilot works in, or use the GitHub CLI (gh) instead.")
        case (_, false) where cloud.listed[service] == 0:
            return String(localized: "Connected. \(service.toolName) lists no cloud tasks right now. A new one shows up in Agents when you open it or come back to your Mac.", comment: "A cloud account in Settings: the service answered with an empty list")
        case (_, false) where cloud.listed[service] != nil:
            return String(localized: "Connected. Tasks \(service.toolName) lists: \(cloud.listed[service] ?? 0). Running ones show in Agents, finished ones for half an hour after. PancakeNotch asks again while one runs, and when you're back at your Mac.", comment: "A cloud account in Settings: the service's name, then how many tasks its last answer held")
        case (.cursor, false):
            return String(localized: "Your Grok Build cloud agents show up in Agents. PancakeNotch asks Grok Build while one runs, and when you're back at your Mac.")
        case (.github, false) where usesKey:
            return String(localized: "Copilot's tasks show up in Agents. PancakeNotch asks GitHub while one runs, and when you're back at your Mac.")
        case (.github, true):
            return String(localized: "Tasks you give Copilot on GitHub. Connect with a fine-grained token, or use the GitHub CLI (gh) and its sign-in, which also shows CI checks on finished pull requests.")
        case (.github, false):
            return String(localized: "Copilot's tasks show up in Agents, with the checks on finished pull requests. PancakeNotch asks GitHub while one runs, and when you're back at your Mac.")
        }
    }

    /// Where on the service this row's state is settled: its keys while connecting, its permissions once connected.
    private func link(_ state: CloudAgents.State, usesKey: Bool) -> (title: String, page: URL, hint: String) {
        switch service {
        case .cursor:
            (draft != nil ? String(localized: "Make a key in Grok Build") : String(localized: "API keys in Grok Build"), service.keyPage!,
             String(localized: "Opens the API Keys page of Grok's dashboard in your browser."))
        case .github where usesKey:
            (String(localized: "Token permissions on GitHub"), URL(string: "https://github.com/settings/personal-access-tokens")!,
             String(localized: "Opens your fine-grained tokens on GitHub. Open the token, include the repositories Copilot works in, then under Repository permissions (not Account) add \"Agent tasks\", Read-only."))
        case .github where state != .off && draft == nil:
            (String(localized: "Copilot's tasks on GitHub"), URL(string: "https://github.com/copilot/agents")!,
             String(localized: "Opens the list of Copilot's tasks on GitHub in your browser."))
        case .github:
            (String(localized: "Make a token on GitHub"), service.keyPage!,
             String(localized: "Opens GitHub's new fine-grained token page in your browser. Pick the repositories to follow, then under Repository permissions (not Account) add \"Agent tasks\", Read-only."))
        }
    }
}

/// Under a cloud account's words: the service's own page for this, and PancakeNotch's Help about it.
private struct CloudRowLinks: View {
    let title: String
    let page: URL
    let hint: String
    let topic: HelpTopic

    var body: some View {
        HStack(spacing: 8) {
            Button { NSWorkspace.shared.open(page) } label: {
                Label(title, systemImage: "arrow.up.right").labelStyle(TrailingIconLabelStyle())
            }
            .help(hint)
            Button { NSWorkspace.shared.open(HelpLinks.url(topic)) } label: {
                Label(String(localized: "Help"), systemImage: "arrow.up.right").labelStyle(TrailingIconLabelStyle())
            }
            .help(Text("Opens PancakeNotch's Help about this account in your browser."))
        }
    }
}

private extension CloudService {
    var symbol: String {
        switch self {
        case .cursor: AgentTool.cursor.symbol
        case .github: AgentTool.github.symbol
        }
    }

    /// Who is asked: "Grok Build", "GitHub".
    var toolName: String {
        switch self {
        case .cursor: "Grok Build"
        case .github: "GitHub"
        }
    }
}
