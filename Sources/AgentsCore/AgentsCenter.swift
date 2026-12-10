import AppKit
import Foundation
import Observation

/// Every agent thread PancakeNotch can see, merged from the tools' own files and, after Connect, their
/// hooks (ADR-0037). Event-driven: sources report changes; nothing here runs on a timer. Finished
/// threads are dropped lazily (as long after they were seen as Settings say) whenever something changes
/// or the list is shown.
@MainActor
@Observable
public final class AgentsCenter {
    public let settings: AgentsSettings
    /// Pretend threads for the practice notches (app window, lessons): nothing real is read.
    public let isPractice: Bool

    /// Needs you first (oldest first, so rows with Allow / Deny don't move when another asks), then
    /// working, then finished (newest first). Shown as picked in Settings: its tool not hidden, named the
    /// chosen way, with or without steps and subagents.
    public var threads: [AgentThread] {
        shown.sorted {
            if $0.status.sortRank != $1.status.sortRank { return $0.status.sortRank < $1.status.sortRank }
            if $0.statusSince != $1.statusSince { return $0.status.needsYou ? $0.statusSince < $1.statusSince : $0.statusSince > $1.statusSince }
            return $0.id < $1.id
        }
        .map(presented)
    }

    /// The most urgent thing for the closed notch's ear, or nil when nothing's going on.
    public var attention: AgentsAttention? {
        let values = shown
        let needing = values.count { $0.status.needsYou }
        if needing > 0 { return .needsYou(count: needing) }
        let failed = values.count { $0.status == .failed && !$0.isSeen }
        if failed > 0 { return .failed(count: failed) }
        let unseen = values.count { $0.status.isFinished && !$0.isSeen }
        if unseen > 0 { return .finished(count: unseen) }
        let working = values.count { $0.status == .working }
        return working > 0 ? .working(count: working) : nil
    }

    public var hasFinished: Bool { shown.contains { $0.status.isFinished } }

    /// An agent works or waits for you (Keep Awake holds the Mac awake meanwhile, ADR-0041). Cloud
    /// sessions don't count: they carry on with the Mac asleep.
    public var isBusy: Bool { shown.contains { !$0.status.isFinished && !$0.isCloud } }

    /// The threads of the tools not hidden in Settings, without the helpers that show under another.
    private var shown: [AgentThread] {
        let hidden = settings.hiddenTools
        return storage.values.filter { !hidden.contains($0.tool) && ($0.status.needsYou || !isUnderParent($0)) }
    }

    /// A host app's helper that shows under a conversation in the list: one of its ancestors is a thread
    /// of a tool not hidden (a hidden parent doesn't take its helpers off the list with it).
    private func isUnderParent(_ thread: AgentThread) -> Bool {
        let hidden = settings.hiddenTools
        return ancestors(of: thread.id).contains { storage[$0].map { !hidden.contains($0.tool) } ?? false }
    }

    /// The list came on screen (Devin cloud takes a fresh look).
    @ObservationIgnored var onListShown: (@MainActor () -> Void)?
    @ObservationIgnored var onFinishedCleared: (@MainActor ([String]) -> Void)?
    /// More sources that look again when the list is shown, by name (the CLI cloud services).
    @ObservationIgnored var listShownWatchers: [String: @MainActor () -> Void] = [:]
    /// Who sends a cloud row's quick replies, by the start of its ID ("devin-cloud:").
    @ObservationIgnored var quickReplySenders: [String: @MainActor (_ id: String, _ reply: AgentQuickReply) -> Void] = [:]
    /// Told about needs-you and finishes worth a peek (smart rules applied).
    @ObservationIgnored public var onAlert: (@MainActor (AgentAlert) -> Void)?
    /// A user action in the practice notch, for the lessons.
    @ObservationIgnored public var onPracticeEvent: (@MainActor (AgentsPracticeEvent) -> Void)?

    private var storage: [String: AgentThread] = [:]
    @ObservationIgnored private var pendingFinishAlerts: [String: AgentThread] = [:]

    /// File sources finish relationship discovery before deciding whether a completion is a root peek.
    func finishDiscovery() {
        let pending = pendingFinishAlerts
        pendingFinishAlerts = [:]
        for (id, previous) in pending {
            // Still reading what it changed: the peek waits for that.
            if summarizing.contains(id) { summaryPending[id] = previous; continue }
            if let thread = storage[id] { alertIfWorthIt(thread, previous: previous) }
        }
    }

    /// Positive host helper boilerplate suppresses finish peeks while its parent record is pending.
    /// It never hides an unresolved conversation or a permission request.
    @ObservationIgnored private var helperEvidence: Set<String> = []

    func noteHelperPrompt(_ prompt: String, for id: String) {
        let header = String(prompt.prefix(100)).components(separatedBy: "\n").first ?? ""
        if header.hasPrefix("Act as the "), header.hasSuffix("sub-agent for this task.") { helperEvidence.insert(id) }
    }

    @ObservationIgnored private var seenAt: [String: Date] = [:]
    /// The process each thread runs in, for "bring its app forward" and "is the user looking at it".
    @ObservationIgnored private var processIDs: [String: pid_t] = [:]
    /// The web page a cloud session opens (its session, or its pull request once finished).
    @ObservationIgnored private var links: [String: URL] = [:]
    /// Apps named by the tool when there's no process ID (a Codex rollout's originator).
    @ObservationIgnored private var hostBundleIDs: [String: String] = [:]
    /// Each thread's project folder path, for its branch.
    @ObservationIgnored private var cwds: [String: String] = [:]
    /// The commit HEAD was on when each thread's current stretch of work began, for its done summary.
    @ObservationIgnored private(set) var starts: [String: GitSummary.Start] = [:]
    /// The finish waiting for its done summary before it peeks: the thread as it was before.
    @ObservationIgnored private var summaryPending: [String: AgentThread] = [:]
    /// Threads whose done summary is being read.
    @ObservationIgnored private var summarizing: Set<String> = []
    /// Threads whose title came from the tool (not just their project folder).
    @ObservationIgnored private var hasOwnTitle: Set<String> = []
    @ObservationIgnored private var listViewers = 0
    private var listVisible: Bool { listViewers > 0 }
    @ObservationIgnored private var live: LiveAgentSources?
    @ObservationIgnored private var practice: PracticeAgents?

    /// How far back a thread that finished before launch is still shown (and the default time a finished
    /// thread stays after it was seen).
    nonisolated static let keepAfterSeen: TimeInterval = 30 * 60
    /// A finish pops up only after this much work.
    nonisolated static let worthAPeek: TimeInterval = 30

    public init(settings: AgentsSettings) {
        self.settings = settings
        isPractice = false
    }

    private init(practiceSettings: AgentsSettings) {
        settings = practiceSettings
        isPractice = true
    }

    /// Pretend threads (a Claude Code thread working, a Codex one asking to run a command, a finished
    /// Cursor one) that answer Allow / Deny like the real thing.
    public static func practice(now: Date = .now) -> AgentsCenter {
        let center = AgentsCenter(practiceSettings: AgentsSettings(defaults: UserDefaults(suiteName: "PancakeNotch.practice.agents") ?? .standard))
        center.practice = PracticeAgents(center: center)
        center.reset(now: now)
        return center
    }

    /// No threads at all: pictures of the empty states.
    public static func practiceEmpty() -> AgentsCenter {
        AgentsCenter(practiceSettings: AgentsSettings(defaults: UserDefaults(suiteName: "PancakeNotch.practice.agents") ?? .standard))
    }

    /// The practice threads plus one asking to change a file (the off-screen snapshot's review screen).
    public static func practiceWithEdit(now: Date = .now) -> AgentsCenter {
        let center = practice(now: now)
        let thread = PracticeAgents.editingThread(now: now)
        center.storage[thread.id] = thread
        center.hasOwnTitle.insert(thread.id)
        return center
    }

    /// Devin cloud sessions only, one of each kind (the off-screen snapshot).
    public static func practiceCloud(now: Date = .now) -> AgentsCenter {
        let center = practiceEmpty()
        for thread in PracticeAgents.cloudThreads(now: now) {
            center.storage[thread.id] = thread
            center.hasOwnTitle.insert(thread.id)
        }
        return center
    }

    /// Puts the practice threads back (after a try, or when a lesson starts again).
    public func reset(now: Date = .now) {
        guard isPractice else { return }
        storage = Dictionary(uniqueKeysWithValues: PracticeAgents.threads(now: now).map { ($0.id, $0) })
        seenAt = [:]
        hasOwnTitle = Set(storage.keys)
    }

    // MARK: Running

    /// Starts following the tools (the Agents module was switched on).
    public func start() {
        guard !isPractice, live == nil else { return }
        let sources = LiveAgentSources(center: self)
        live = sources
        sources.start()
        if listVisible { sources.setDetailed(true) }
    }

    /// Stops following them and forgets every thread.
    public func stop() {
        live?.stop()
        live = nil
        storage = [:]
        helperEvidence = []
        pendingFinishAlerts = [:]
        seenAt = [:]
        processIDs = [:]
        hostBundleIDs = [:]
        links = [:]
        cwds = [:]
        hasOwnTitle = []
    }

    /// A configured account folder changed. Restart the file sources so both tools follow the new set.
    public func refreshAccounts() {
        guard !isPractice, live != nil else { return }
        live?.stop()
        let sources = LiveAgentSources(center: self)
        live = sources
        sources.start()
        if listVisible { sources.setDetailed(true) }
    }

    /// The list is on screen: finished threads count as seen, and the current steps are read.
    public func listShown() {
        listViewers += 1
        let now = Date()
        for (id, thread) in storage where thread.status.isFinished && !thread.isSeen {
            storage[id]?.isSeen = true
            seenAt[id] = now
        }
        prune(now: now)
        live?.setDetailed(true)
        onListShown?()
        for watcher in listShownWatchers.values { watcher() }
    }

    public func listHidden() {
        listViewers = max(0, listViewers - 1)
        if !listVisible { live?.setDetailed(false) }
    }

    /// "Clear finished": remove completed rows, preserving the ancestors of work still in progress.
    public func clearFinished() {
        let protected = Set(storage.values.filter { !$0.status.isFinished }.flatMap { ancestors(of: $0.id) })
        let cleared = storage.values.filter { $0.status.isFinished && !protected.contains($0.id) }.map(\.id)
        for id in cleared { forget(id) }
        onFinishedCleared?(cleared)
        if isPractice { onPracticeEvent?(.cleared) }
    }

    // MARK: Answering and opening

    /// Allow once / Deny the request `shown` was showing. Nothing happens if it was answered, or another
    /// request took its place, since.
    public func allow(_ shown: AgentThread) { answer(shown, allow: true) }
    public func deny(_ shown: AgentThread) { answer(shown, allow: false) }

    private func answer(_ shown: AgentThread, allow: Bool) {
        let id = shown.id
        guard let approval = storage[id]?.approval, approval == shown.approval else { return }
        if let practice {
            practice.answer(id, allow: allow)
            onPracticeEvent?(allow ? .allowed : .denied)
            return
        }
        live?.answer(threadID: id, requestID: approval.requestID, allow: allow)
    }

    /// Sends a cloud session one of its quick replies ("Stop"). Nothing happens once it no
    /// longer offers that reply.
    public func quickReply(_ reply: AgentQuickReply, to shown: AgentThread) {
        let id = shown.id
        guard storage[id]?.quickReplies.contains(reply) == true else { return }
        if isPractice {
            practice?.reply(id, reply)
            onPracticeEvent?(.replied)
            return
        }
        quickReplySenders.first { id.hasPrefix($0.key) }?.value(id, reply)
    }

    /// Brings the thread's app forward. A pending permission request goes back to the app, so it can
    /// be answered there.
    public func open(_ id: String) {
        guard let thread = storage[id], thread.canOpen else { return }
        if isPractice {
            onPracticeEvent?(.opened)
            return
        }
        if let link = links[id] {
            NSWorkspace.shared.open(link)
            return
        }
        live?.handBack(threadID: id)
        hostApp(for: id)?.activate()
    }

    /// The app the thread runs in (Terminal, Ghostty, VS Code, T3 Code, the Codex app…).
    func hostApp(for id: String) -> NSRunningApplication? {
        if let pid = processIDs[id], let app = HostApps.app(containing: pid) { return app }
        if let bundleID = hostBundleIDs[id] {
            return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        }
        return nil
    }

    /// The user is looking at the thread's app (it's in front): no peek, and requests go back to it.
    func isFrontmost(_ id: String) -> Bool {
        guard let app = hostApp(for: id) else { return false }
        return app.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    // MARK: Updates from the sources

    /// What a source learned about one thread. Fields left nil don't change.
    struct Update: Sendable {
        var id: String
        var tool: AgentTool
        var at: Date
        var accountID: String?
        var title: String?
        var lastMessage: String?
        var cwd: String?
        var status: AgentStatus?
        /// `.some(nil)` clears it.
        var step: String??
        /// Ignored while the thread has a pending approval, unless the same update ends it.
        var request: String??
        var approval: PendingApproval??
        var processID: pid_t?
        var hostBundleID: String?
        /// A project name of its own, for threads with no folder on this Mac (cloud sessions).
        var project: String?
        /// Where it runs, when that isn't an app on this Mac ("the cloud").
        var hostName: String?
        /// The web page a click opens: a cloud session. `.some(nil)` takes it away.
        var link: URL??
        /// A finished cloud agent's pull request, whose checks show on its row. `.some(nil)` takes it away.
        var pullRequest: URL??
        /// What can be answered from its row (a cloud session's Stop). Nil keeps them.
        var quickReplies: [AgentQuickReply]?
        /// Only adds the thread if it's new (a session seen idle at launch): no alerts.
        var quietly = false
    }

    func apply(_ update: Update, deferFinishAlert: Bool = false) {
        let previous = storage[update.id]
        var thread = previous ?? AgentThread(
            id: update.id, tool: update.tool, title: "", project: "", status: update.status ?? .working,
            statusSince: update.at, isSeen: update.quietly
        )
        if let accountID = update.accountID { thread.accountID = accountID }
        if let cwd = update.cwd, !cwd.isEmpty {
            thread.project = URL(fileURLWithPath: cwd).lastPathComponent
            // The branch can change between turns: look again when one starts.
            if cwd != cwds[update.id] || (update.status == .working && previous?.status != .working) {
                cwds[update.id] = cwd
                thread.branch = GitBranch.name(cwd: cwd)
            }
        }
        if let project = update.project, !project.isEmpty { thread.project = project }
        if let link = update.link {
            links[update.id] = link
            thread.isCloud = true
        }
        if let hostName = update.hostName { thread.hostName = hostName }
        if let pullRequest = update.pullRequest {
            if pullRequest != thread.pullRequest { thread.checks = nil }
            thread.pullRequest = pullRequest
        }
        if let replies = update.quickReplies { thread.quickReplies = replies }
        if let title = update.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            thread.title = title
            hasOwnTitle.insert(update.id)
        }
        // Until it has a title of its own, it goes by its project folder.
        if !hasOwnTitle.contains(update.id) { thread.title = thread.project.isEmpty ? update.tool.name : thread.project }
        if let message = AgentNames.oneLine(update.lastMessage) { thread.lastMessage = message }
        if let step = update.step { thread.step = step }
        // A pending request's words stay as they arrived until it's answered, handed back or over.
        let endsApproval = update.approval != nil || update.status.map { !$0.needsYou } == true
        if let request = update.request, thread.approval == nil || endsApproval { thread.request = request }
        if let approval = update.approval { thread.approval = approval }
        if let pid = update.processID, pid > 0 { processIDs[update.id] = pid }
        if let bundleID = update.hostBundleID { hostBundleIDs[update.id] = bundleID }

        if let status = update.status, previous == nil || previous?.status != status {
            if status == .working, previous?.status != .working, !(previous?.status.needsYou ?? false) {
                thread.workStarted = update.at
                thread.doneSummary = nil
                noteStart(of: update.id)
            }
            thread.status = status
            thread.statusSince = update.at
            if !status.needsYou {
                if update.request == nil { thread.request = nil }
                thread.approval = nil
            }
            if status.isFinished {
                thread.subagents = []
                if update.step == nil { thread.step = nil }
                thread.isSeen = update.quietly || listVisible
                if thread.isSeen { seenAt[update.id] = update.at }
            } else {
                thread.isSeen = false
                seenAt[update.id] = nil
            }
        }
        if !isPractice {
            if thread.isCloud {
                thread.canOpen = links[update.id] != nil
            } else {
                let host = hostApp(for: update.id)
                thread.canOpen = host != nil
                thread.hostName = host?.localizedName ?? thread.hostName
            }
        }
        storage[update.id] = thread
        let summarizes = !update.quietly && thread.status == .done && previous?.status != .done && summarize(update.id)
        if summarizes, let previous {
            // The peek waits (a moment) for what changed, so it can show it.
            if deferFinishAlert { pendingFinishAlerts[thread.id] = previous } else { summaryPending[update.id] = previous }
        } else if !update.quietly {
            if deferFinishAlert, thread.status.isFinished, let previous, previous.status != thread.status { pendingFinishAlerts[thread.id] = previous }
            else { alertIfWorthIt(thread, previous: previous) }
        }
        prune(now: update.at)
    }

    /// A thread's helpers, all at once (Claude Code's subagent files). Only the working ones are kept.
    func setSubagents(_ subagents: [AgentSubagent], of parentID: String) {
        guard let thread = storage[parentID], !thread.status.isFinished else { return }
        let working = subagents.filter { !$0.status.isFinished }.sorted { $0.statusSince == $1.statusSince ? $0.id < $1.id : $0.statusSince < $1.statusSince }
        if thread.subagents != working { storage[parentID]?.subagents = working }
    }

    /// One helper changed (a Codex spawned agent): kept while it works, dropped once it finishes.
    func updateSubagent(_ subagent: AgentSubagent, of parentID: String) {
        guard var list = storage[parentID]?.subagents else { return }
        list.removeAll { $0.id == subagent.id }
        list.append(subagent)
        setSubagents(list, of: parentID)
    }

    /// The thread's session ended (the tool quit). A working or waiting thread counts as stopped.
    func ended(_ id: String, at date: Date) {
        guard let thread = storage[id] else { return }
        if !thread.subagents.isEmpty { storage[id]?.subagents = [] }
        if thread.status.isFinished { return }
        apply(Update(id: id, tool: thread.tool, at: date, status: .stopped))
    }

    /// Drops a thread without a trace (an idle session that never worked, a practice reset).
    func forget(_ id: String) {
        storage[id] = nil
        helperEvidence.remove(id)
        pendingFinishAlerts[id] = nil
        seenAt[id] = nil
        processIDs[id] = nil
        hostBundleIDs[id] = nil
        links[id] = nil
        cwds[id] = nil
        starts[id] = nil
        summaryPending[id] = nil
        summarizing.remove(id)
        hasOwnTitle.remove(id)
    }

    // MARK: Done summary (issue #65)

    /// The folder as a stretch of work begins, so its summary covers only what changes during it.
    private func noteStart(of id: String) {
        starts[id] = nil
        guard !isPractice, let cwd = cwds[id], storage[id]?.isCloud != true else { return }
        Task { [weak self] in
            let start = await GitSummary.start(cwd: cwd)
            guard let self, self.cwds[id] == cwd, self.storage[id]?.status.isFinished == false else { return }
            self.starts[id] = start
        }
    }

    /// Reads what the finished thread changed, once. False when there's nothing to read (no folder on
    /// this Mac, a cloud session, a practice thread).
    private func summarize(_ id: String) -> Bool {
        guard !isPractice, let cwd = cwds[id], let thread = storage[id], !thread.isCloud, GitSummary.executable != nil else { return false }
        let start = starts[id]
        let finishedAt = thread.statusSince
        summarizing.insert(id)
        Task { [weak self] in
            let summary = await GitSummary.summary(cwd: cwd, since: start, branch: thread.branch)
            guard let self else { return }
            self.summarizing.remove(id)
            let previous = self.summaryPending.removeValue(forKey: id)
            guard var current = self.storage[id], current.status == .done else { return }
            if current.statusSince == finishedAt {
                current.doneSummary = summary
                self.storage[id] = current
            }
            if let previous { self.alertIfWorthIt(current, previous: previous) }
        }
        return true
    }

    /// The project folder of a local thread, for Open in editor and Open terminal here.
    public func folder(of id: String) -> URL? {
        guard let thread = storage[id], !thread.isCloud else { return nil }
        if isPractice { return thread.doneSummary == nil ? nil : FileManager.default.homeDirectoryForCurrentUser }
        return cwds[id].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The editor Open in editor uses for the thread: the app it runs in when that's an editor, else the
    /// first editor installed.
    public func editor(for id: String) -> EditorApp? {
        if isPractice { return EditorApp(name: storage[id]?.hostName ?? "Cursor", url: nil) }
        if let host = hostApp(for: id), let bundleID = host.bundleIdentifier, EditorApp.editors.contains(bundleID),
           let url = host.bundleURL {
            return EditorApp(name: host.localizedName ?? url.deletingPathExtension().lastPathComponent, url: url)
        }
        return EditorApp.installed()
    }

    /// Opens the thread's project folder in its editor.
    public func openInEditor(_ id: String) {
        if isPractice { onPracticeEvent?(.opened); return }
        guard let folder = folder(of: id), let editor = editor(for: id)?.url else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Opens a terminal window in the thread's project folder: in the terminal it runs in, else Terminal.
    public func openTerminal(_ id: String) {
        if isPractice { onPracticeEvent?(.opened); return }
        guard let folder = folder(of: id) else { return }
        let host = hostApp(for: id)
        let terminal = host.flatMap { app in app.bundleIdentifier.flatMap { EditorApp.terminals.contains($0) ? app.bundleURL : nil } }
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        guard let terminal else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    func thread(_ id: String) -> AgentThread? { storage[id] }

    /// The cloud rows showing a pull request.
    func cloudPullRequests() -> [AgentThread] {
        storage.values.filter { $0.isCloud && $0.pullRequest != nil }.sorted { $0.id < $1.id }
    }

    /// A pull request's CI checks, on the row showing it.
    func setChecks(_ checks: PullRequestChecks?, for id: String) {
        guard storage[id] != nil, storage[id]?.checks != checks else { return }
        storage[id]?.checks = checks
    }

    func setQuickReplyFeedback(_ notice: String?, replies: [AgentQuickReply], for id: String) {
        guard var thread = storage[id] else { return }
        thread.quickReplyNotice = notice
        thread.quickReplies = replies
        storage[id] = thread
    }

    func clearChecks() {
        for (id, thread) in storage where thread.checks != nil { storage[id]?.checks = nil }
    }

    /// Every thread, helpers and hidden tools included.
    var allThreads: [AgentThread] { Array(storage.values) }

    /// The thread as Settings say to show it, with retained host descendants among
    /// its subagents (even once its own turn is over: the helpers carry on).
    private func presented(_ thread: AgentThread) -> AgentThread {
        var shown = thread
        shown.title = thread.name(settings.nameStyle)
        shown.byline = thread.byline(settings.detailStyle, name: shown.title)
        if !settings.showsSteps { shown.step = nil }
        if settings.showsSubagents {
            let hidden = settings.hiddenTools
            let helpers = storage.values.filter { !hidden.contains($0.tool) && !$0.status.needsYou && ancestors(of: $0.id).contains(thread.id) }.map { helper in
                AgentSubagent(id: helper.id, title: helper.helperTitle ?? helper.name(settings.nameStyle),
                              status: helper.status, statusSince: helper.statusSince)
            }
            if !helpers.isEmpty {
                shown.subagents = (thread.subagents + helpers).sorted {
                    $0.statusSince == $1.statusSince ? $0.id < $1.id : $0.statusSince < $1.statusSince
                }
            }
        } else {
            shown.subagents = []
        }
        return shown
    }

    /// `childID` is a helper a host app started for `parentID`.
    func setParent(of childID: String, to parentID: String, title: String?) {
        guard childID != parentID, !ancestors(of: parentID).contains(childID), var thread = storage[childID], thread.parentID != parentID else { return }
        thread.parentID = parentID
        thread.helperTitle = title
        storage[childID] = thread
    }

    func clearParent(of id: String) {
        storage[id]?.parentID = nil
        storage[id]?.helperTitle = nil
    }

    /// Ancestor traversal handles descendants consistently and refuses cycles.
    private func ancestors(of id: String) -> [String] {
        var result: [String] = [], seen: Set<String> = [id]
        var next = storage[id]?.parentID
        while let parent = next, seen.insert(parent).inserted {
            result.append(parent)
            next = storage[parent]?.parentID
        }
        return result
    }

    private func alertIfWorthIt(_ thread: AgentThread, previous: AgentThread?) {
        guard thread.status != previous?.status, !settings.hiddenTools.contains(thread.tool), (!isUnderParent(thread) || thread.status.needsYou),
              !isFrontmost(thread.id) else { return }
        switch thread.status {
        case .needsYou where settings.peeksOnNeedsYou:
            onAlert?(AgentAlert(kind: .needsYou, thread: presented(thread)))
        case .done, .failed:
            guard !helperEvidence.contains(thread.id), settings.peeksOnFinish, let previous, !previous.status.isFinished,
                  let started = previous.workStarted ?? thread.workStarted,
                  Date().timeIntervalSince(started) >= Self.worthAPeek else { return }
            onAlert?(AgentAlert(kind: thread.status == .failed ? .failed : .finished, thread: presented(thread)))
        default:
            break
        }
    }

    private func prune(now: Date) {
        guard let keep = settings.keepFinished.interval else { return }
        for (id, seen) in seenAt where now.timeIntervalSince(seen) > keep {
            // Keep every ancestor until its retained descendants have gone, including grandchildren.
            let hasRetainedDescendants = storage.values.contains { $0.id != id && ancestors(of: $0.id).contains(id) }
            if storage[id]?.status.isFinished ?? true, !hasRetainedDescendants { forget(id) }
        }
    }
}

/// What the user did in a practice notch, for the lessons.
public enum AgentsPracticeEvent: Equatable, Sendable {
    case allowed, denied, opened, cleared, replied
}
