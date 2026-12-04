import AppKit
import Foundation
import Observation

/// Devin's cloud sessions in Agents and AI Usage (issue #55). They run on Devin's servers, so nothing on
/// this Mac hears about them: after the user connects with a personal access token, PancakeNotch asks
/// Devin's API. Off until connected, and it asks only when there's a reason to:
/// - when connecting, when the Agents list or AI Usage comes on screen, and when the user comes back to
///   the Mac or switches apps (at most every two minutes);
/// - and, only while a session works or waits for the user, once a minute (one sleeping Task).
/// With every session finished and nobody looking, it doesn't ask at all.
@MainActor
@Observable
public final class DevinCloud {
    public enum Phase: Equatable, Sendable {
        case notConnected
        /// Checking a new key.
        case connecting
        case connected
    }

    public private(set) var phase: Phase
    /// Something to tell the user in Settings about the connection or a session action.
    public var problem: String? { connectionProblem ?? actionProblem }
    private var connectionProblem: String?
    private var actionProblem: String?
    /// The account's name on Devin, once known.
    public private(set) var userName: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: any DevinTokenStore
    /// Goes up with every connect, cancel and disconnect: a connect that's no longer the latest stops.
    @ObservationIgnored private var connecting = 0
    @ObservationIgnored private let send: DevinCloudAPI.Send
    @ObservationIgnored private weak var agents: AgentsCenter?
    @ObservationIgnored private weak var usage: UsageCenter?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var identity: DevinCloudIdentity?
    /// The threads it put in the Agents list, and whether the last check saw each one still going.
    @ObservationIgnored private var shownIDs: Set<String> = []
    /// The cloud sessions that were waiting on the user, kept over relaunches so a session that
    /// fell asleep while waiting still shows "!".
    @ObservationIgnored private var waitingIDs: Set<String>
    @ObservationIgnored private var actions: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var hasCheckedOnce = false
    @ObservationIgnored private var lastCheck: Date?
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var next: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    /// While a session works.
    nonisolated static let workingGap: TimeInterval = 60
    /// While sessions only wait for the user.
    nonisolated static let waitingGap: TimeInterval = 120
    /// After Devin asked to slow down, or couldn't be reached while something runs.
    nonisolated static let slowGap: TimeInterval = 300
    /// The least time between checks caused by switching apps or waking.
    nonisolated static let activityGap: TimeInterval = 120
    /// The least time between checks caused by the list or AI Usage coming on screen.
    nonisolated static let lookGap: TimeInterval = 15
    /// How far back sessions are read (AI Usage's longest range).
    nonisolated static let history: TimeInterval = 31 * 86_400
    nonisolated static let idPrefix = "devin-cloud:"
    private static let connectedKey = "devinCloud.connected"
    private static let userNameKey = "devinCloud.userName"
    private static let waitingKey = "devinCloud.waiting"

    public convenience init() {
        self.init(defaults: .standard, store: DevinKeychain(), send: DevinCloudAPI.ephemeralSend)
    }

    /// Not connected, and never asks anything (app-window snapshots).
    public static func preview() -> DevinCloud {
        DevinCloud(defaults: UserDefaults(suiteName: "PancakeNotch.preview.devinCloud") ?? .standard, store: NoStore(),
                   send: { _ in throw URLError(.notConnectedToInternet) })
    }

    struct NoStore: DevinTokenStore {
        func read() -> String? { nil }
        func save(_ token: String) -> Bool { false }
        func delete() -> Bool { true }
    }

    init(defaults: UserDefaults, store: any DevinTokenStore, send: @escaping DevinCloudAPI.Send) {
        self.defaults = defaults
        self.store = store
        self.send = send
        let connected = defaults.bool(forKey: Self.connectedKey)
        phase = connected ? .connected : .notConnected
        userName = connected ? defaults.string(forKey: Self.userNameKey) : nil
        waitingIDs = connected ? Set(defaults.stringArray(forKey: Self.waitingKey) ?? []) : []
    }

    // MARK: Connecting

    /// Checks the key with Devin, then keeps it in the Keychain. Returns why it didn't work, or nil.
    @discardableResult
    public func connect(token raw: String) async -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let maker = CloudKeyMaker.of(key), maker != .devin {
            return CloudAgents.belongsElsewhere(maker, not: AgentTool.devin.name)
        }
        guard key.hasPrefix("cog_"), key.count > 8, !key.contains(where: \.isWhitespace) else {
            return String(localized: "That isn't a personal access token. It starts with cog_.", comment: "Devin cloud: the pasted key has the wrong form")
        }
        phase = .connecting
        connectionProblem = nil
        actionProblem = nil
        connecting += 1
        let attempt = connecting
        do throws(DevinCloudAPI.Failure) {
            let api = DevinCloudAPI(token: key, send: send)
            let found = try await api.identity()
            // Cancelled meanwhile: nothing more is asked, saved or shown.
            guard connecting == attempt else { return nil }
            guard let org = found.sessionsOrg else {
                phase = .notConnected
                return String(localized: "Devin didn't say which organization this token belongs to.", comment: "Devin cloud: connect failed")
            }
            // Reading the sessions once proves the token may do what's needed, before anything is saved.
            let now = Date()
            let (items, complete) = try await api.sessions(org: org, user: found.userId, since: now.addingTimeInterval(-Self.history))
            guard connecting == attempt else { return nil }
            guard store.save(key) else {
                phase = .notConnected
                return String(localized: "The token couldn't be saved in the Keychain.", comment: "Devin cloud: connect failed")
            }
            token = key
            identity = found
            userName = found.userName
            defaults.set(true, forKey: Self.connectedKey)
            defaults.set(found.userName, forKey: Self.userNameKey)
            phase = .connected
            lastCheck = now
            show(mine(items), complete: complete, now: Date())
            resume()
            return nil
        } catch {
            guard connecting == attempt else { return nil }
            phase = .notConnected
            return switch error {
            case .rejected: String(localized: "Devin didn't accept this token. Check it hasn't expired.", comment: "Devin cloud: connect failed")
            case .forbidden: Self.forbiddenText
            case .slowDown, .unavailable: String(localized: "Couldn't reach Devin. Check your connection and try again.", comment: "Devin cloud: connect failed")
            }
        }
    }

    /// The user backed out of connecting: an answer still on its way saves nothing.
    public func cancelConnect() {
        guard phase == .connecting else { return }
        connecting += 1
        phase = .notConnected
    }

    /// Forgets the key and every cloud session it showed.
    public func disconnect() {
        connecting += 1
        let removed = store.delete()
        defaults.removeObject(forKey: Self.connectedKey)
        defaults.removeObject(forKey: Self.userNameKey)
        defaults.removeObject(forKey: Self.waitingKey)
        waitingIDs = []
        for task in actions.values { task.cancel() }
        actions.removeAll()
        phase = .notConnected
        connectionProblem = nil
        actionProblem = nil
        userName = nil
        token = nil
        identity = nil
        pause()
        forgetShown()
        usage?.setDevinUsage(nil)
        // Not followed any more, but the key is still on this Mac: say so instead of "disconnected".
        if !removed { connectionProblem = Self.keyRemains(String(localized: "Devin cloud", comment: "Devin's hosted agent service")) }
    }

    static let keyUnreadable = String(localized: "Couldn't read the Devin token from your Keychain. Unlock it, then open Agents to try again.", comment: "Devin cloud: the saved token can't be read right now")

    /// `name` is the Keychain item's name after "PancakeNotch: ".
    static func keyRemains(_ name: String) -> String {
        String(localized: "No longer followed, but the key couldn't be removed from your Keychain. Delete \"PancakeNotch: \(name)\" in Keychain Access.", comment: "A cloud account in Settings: disconnecting couldn't delete the key")
    }

    // MARK: Following

    /// What it feeds: the Agents list while Agents is on, AI Usage while that's on (nil: off).
    public func follow(agents: AgentsCenter?, usage: UsageCenter?) {
        // Something new to fill: look now, however recent the last check.
        if (agents !== self.agents && agents != nil) || (usage !== self.usage && usage != nil) { lastCheck = nil }
        if agents !== self.agents {
            forgetShown()
            self.agents?.onListShown = nil
            self.agents?.quickReplySenders[Self.idPrefix] = nil
            self.agents = agents
            agents?.onListShown = { [weak self] in self?.checkIfOlder(than: Self.lookGap) }
            agents?.quickReplySenders[Self.idPrefix] = { [weak self] id, reply in self?.send(reply, to: id) }
        }
        if usage !== self.usage {
            self.usage?.setDevinUsage(nil)
            self.usage?.onViewShown = nil
            self.usage = usage
            usage?.onViewShown = { [weak self] in self?.checkIfOlder(than: Self.lookGap) }
        }
        resume()
    }

    private var isFollowing: Bool { phase == .connected && (agents != nil || usage != nil) }

    private func resume() {
        guard isFollowing else { pause(); return }
        // New sessions matter to the Agents list; AI Usage looks again whenever it's opened.
        if agents != nil { watchActivity() } else { stopWatchingActivity() }
        checkIfOlder(than: Self.lookGap)
    }

    private func stopWatchingActivity() {
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
    }

    private func pause() {
        next?.cancel()
        next = nil
        checking?.cancel()
        checking = nil
        stopWatchingActivity()
    }

    /// Coming back to the Mac, or to another app, is a good moment to look (no timer while idle).
    private func watchActivity() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkIfOlder(than: Self.activityGap) }
            }
            observers.append((workspace, token))
        }
    }

    func checkIfOlder(than gap: TimeInterval, now: Date = .now) {
        guard isFollowing else { return }
        if let lastCheck, now.timeIntervalSince(lastCheck) < gap { return }
        check()
    }

    /// Asks Devin now (or right after the check already on its way).
    func check() {
        guard isFollowing else { return }
        guard checking == nil else { again = true; return }
        next?.cancel()
        next = nil
        checking = Task { [weak self] in
            await self?.run()
            guard let self, !Task.isCancelled else { return }
            self.checking = nil
            if self.again {
                self.again = false
                // The check that just ended came back with fresh data: a queued look waits.
                self.checkIfOlder(than: Self.lookGap)
            }
        }
    }

    /// Waits for actions and checks in progress (tests).
    func settle() async {
        while let task = actions.values.first ?? checking { await task.value }
    }

    private func run() async {
        guard !Task.isCancelled else { return }
        if token == nil {
            do {
                token = try store.read()
            } catch {
                // Not the same as no token: it stays where it is and connected, and is tried again.
                connectionProblem = Self.keyUnreadable
                schedule(after: Self.slowGap)
                return
            }
        }
        guard let token else {
            connectionProblem = String(localized: "The Devin token is missing from the Keychain. Connect again.", comment: "Devin cloud")
            disconnectKeepingProblem()
            return
        }
        let api = DevinCloudAPI(token: token, send: send)
        let now = Date()
        lastCheck = now
        do throws(DevinCloudAPI.Failure) {
            if identity == nil {
                let found = try await api.identity()
                guard !Task.isCancelled else { return }
                identity = found
                userName = found.userName
                defaults.set(found.userName, forKey: Self.userNameKey)
            }
            guard let org = identity?.sessionsOrg else { throw DevinCloudAPI.Failure.unavailable }
            let (items, complete) = try await api.sessions(org: org, user: identity?.userId, since: now.addingTimeInterval(-Self.history))
            guard !Task.isCancelled, isFollowing else { return }
            connectionProblem = nil
            show(mine(items), complete: complete, now: Date())
        } catch {
            guard !Task.isCancelled else { return }
            switch error {
            case .rejected:
                connectionProblem = String(localized: "Devin stopped accepting the token. Connect again with a new one.", comment: "Devin cloud")
                disconnectKeepingProblem()
            case .forbidden:
                // The token still works, so it stays: a new one would hit the same wall.
                connectionProblem = String(localized: "This token can't read your Devin sessions. In Devin, give it permission to view sessions, then open Agents to try again.",
                                 comment: "Devin cloud: the token works but lacks the right to list sessions")
            case .slowDown:
                schedule(after: Self.slowGap)
            case .unavailable:
                connectionProblem = String(localized: "Couldn't reach Devin. It tries again when you're back.", comment: "Devin cloud")
                if shownIDs.contains(where: { agents?.thread($0)?.status.isFinished == false }) { schedule(after: Self.slowGap) }
            }
        }
    }

    private static var forbiddenText: String {
        String(localized: "This token can't read your Devin sessions. In Devin, give it permission to view sessions, then connect again.",
               comment: "Devin cloud: the token works but lacks the right to list sessions")
    }

    /// The key owner's sessions (Devin filters already; this is a second check), not archived.
    private func mine(_ items: [DevinCloudSession]) -> [DevinCloudSession] {
        items.filter { $0.isArchived != true && ($0.userId == nil || identity?.userId == nil || $0.userId == identity?.userId) }
    }

    private func disconnectKeepingProblem() {
        let reason = connectionProblem
        disconnect()
        if connectionProblem == nil { connectionProblem = reason }
    }

    /// Puts the sessions in the Agents list and AI Usage, then plans the next check.
    func show(_ sessions: [DevinCloudSession], complete: Bool, now: Date) {
        usage?.setDevinUsage(DevinCloudUsage(sessions: sessions.compactMap { session in
            guard let started = session.createdAt else { return nil }
            return .init(id: session.sessionId, title: Self.title(session), started: started, acus: session.acusConsumed ?? 0)
        }, updatedAt: now, isComplete: complete))

        var stillGoing = false, working = false
        if let agents {
            var seen: Set<String> = []
            for session in sessions {
                guard let mapped = session.agentStatus else { continue }
                var (status, reason) = mapped
                let id = Self.idPrefix + session.sessionId
                let previous = agents.thread(id)
                let changed = min(now, session.updatedAt ?? now)
                // A session that fell asleep while waiting still needs a reply, even after a relaunch.
                if session.isAsleep {
                    let need: AgentNeed? = if case .needsYou(let waiting)? = previous?.status { waiting } else { nil }
                    if need != nil || waitingIDs.contains(session.sessionId) {
                        status = .needsYou(need ?? .input)
                        reason = String(localized: "Asleep, waiting for you", comment: "Devin cloud session: paused while it waited for the user")
                    } else if previous?.status == .done {
                        (status, reason) = (.done, nil)
                    }
                }
                // A session that finished a while before it was first seen isn't news.
                if previous == nil, status.isFinished, now.timeIntervalSince(changed) > AgentsCenter.keepAfterSeen { continue }
                seen.insert(id)
                if status.needsYou {
                    waitingIDs.insert(session.sessionId)
                } else {
                    waitingIDs.remove(session.sessionId)
                }
                if !status.isFinished, !session.isAsleep { stillGoing = true }
                if status == .working { working = true }
                // Working rows count from the start; the others from when they began waiting or stopped.
                let at = previous == nil && status == .working ? (session.createdAt ?? changed) : changed
                agents.apply(.init(
                    id: id, tool: .devin, at: at, title: Self.title(session),
                    status: status, request: .some(status.needsYou ? reason : nil),
                    project: Self.byline(session, reason: status.needsYou ? nil : reason),
                    hostName: String(localized: "the cloud", comment: "Where a cloud agent runs, after 'Devin in'"),
                    link: .some(session.link),
                    pullRequest: .some(status.isFinished ? session.pullRequest : nil),
                    quickReplies: actions[id] == nil ? Self.replies(for: status) : [],
                    // The first look shows what's going on without popping up, except for what needs you.
                    quietly: !hasCheckedOnce && !status.needsYou
                ))
            }
            // A session gone from the list (archived, deleted) while it still ran is over.
            if complete {
                for id in shownIDs.subtracting(seen) {
                    if let thread = agents.thread(id), !thread.status.isFinished {
                        agents.apply(.init(id: id, tool: thread.tool, at: now, status: .stopped, quickReplies: []))
                    }
                }
            }
            shownIDs.formUnion(seen)
            defaults.set(waitingIDs.sorted(), forKey: Self.waitingKey)
        }
        hasCheckedOnce = true
        if working { schedule(after: Self.workingGap) }
        else if stillGoing { schedule(after: Self.waitingGap) }
    }

    private static func replies(for status: AgentStatus) -> [AgentQuickReply] {
        status.isFinished ? [.archive] : [.stop]
    }

    /// Keep the current status while Devin handles the action, and hide its button until Devin answers.
    func send(_ reply: AgentQuickReply, to id: String) {
        guard phase == .connected, id.hasPrefix(Self.idPrefix),
              actions[id] == nil, let thread = agents?.thread(id) else { return }
        guard let token = token ?? (try? store.read()) else {
            showActionProblem(Self.keyUnreadable, on: thread)
            return
        }
        guard let org = identity?.sessionsOrg else { return }
        let session = String(id.dropFirst(Self.idPrefix.count))
        actionProblem = nil
        agents?.setQuickReplyFeedback(reply.pendingTitle, replies: [], for: id)
        let api = DevinCloudAPI(token: token, send: send)
        actions[id] = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do throws(DevinCloudAPI.Failure) {
                switch reply {
                case .stop: try await api.sleep(org: org, session: session)
                case .archive: try await api.archive(org: org, session: session)
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.actions[id] = nil
                let message = switch error {
                case .forbidden:
                    String(localized: "Your token can't change this Devin session. Open it in Devin to stop or archive it.", comment: "Devin cloud: action permission denied")
                default:
                    String(localized: "Couldn't change that Devin session. Open it in Devin to see its state.", comment: "Devin cloud: a session action failed")
                }
                if let current = self.agents?.thread(id) {
                    self.showActionProblem(message, on: current)
                } else {
                    self.actionProblem = message
                }
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.actions[id] = nil
            self.waitingIDs.remove(session)
            self.defaults.set(self.waitingIDs.sorted(), forKey: Self.waitingKey)
            if reply == .archive {
                self.agents?.forget(id)
            } else {
                self.agents?.setQuickReplyFeedback(nil, replies: [], for: id)
            }
            // Discard a list fetched before the action succeeded. A fresh list can show an unarchived session again.
            self.checking?.cancel()
            self.checking = nil
            self.check()
        }
    }

    private func showActionProblem(_ message: String, on thread: AgentThread) {
        actionProblem = message
        agents?.setQuickReplyFeedback(message, replies: Self.replies(for: thread.status), for: thread.id)
    }

    /// A check is planned (something runs or waits).
    var hasScheduledCheck: Bool { next != nil }

    private func schedule(after seconds: TimeInterval) {
        next?.cancel()
        next = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.check()
        }
    }

    private func forgetShown() {
        if let agents { for id in shownIDs { agents.forget(id) } }
        shownIDs = []
        hasCheckedOnce = false
    }

    private static func title(_ session: DevinCloudSession) -> String {
        let title = session.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? String(localized: "Devin session", comment: "A Devin cloud session without a title") : title
    }

    /// "Devin cloud", then the pull request or why it stopped: "Devin cloud · PR #128 · Merged".
    private static func byline(_ session: DevinCloudSession, reason: String?) -> String {
        [String(localized: "Devin cloud", comment: "Under a Devin cloud session's name"), session.pullRequestLabel, reason]
            .compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Pages

    /// Where to make a personal access token: Devin's Settings › Devin API.
    public static let tokenPage = URL(string: "https://app.devin.ai/settings/devin-api?tab=pats")!
    /// Devin's own usage page (plan limits and credits live there, not in its API).
    public static let usagePage = URL(string: "https://app.devin.ai/settings/usage")!
}
