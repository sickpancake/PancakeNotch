import AgentsCore
import AppKit
import Foundation
import Observation

/// GitHub work that concerns you, read through the GitHub CLI so PancakeNotch never sees its token.
@MainActor
@Observable
public final class GitHubCenter {
    public let settings: GitHubSettings
    public let isPractice: Bool
    public private(set) var pullRequests: [GitHubPullRequest] = []
    public private(set) var issues: [GitHubIssue] = []
    public private(set) var connection: GitHubConnection = .notChecked
    public private(set) var problem: String?
    public private(set) var isRefreshing = false
    public private(set) var lastRefresh: Date?
    /// Practice rows record what would have opened; tests can read these too.
    public private(set) var openedURLs: [URL] = []
    public private(set) var rerunning: Set<String> = []
    /// Practice rows record the explicit Re-run clicks instead of writing to GitHub.
    public private(set) var rerunRequests: [String] = []
    public var onAlert: ((GitHubAlert) -> Void)?

    @ObservationIgnored private let run: CloudCommand.Run
    @ObservationIgnored private let refreshInterval: TimeInterval
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var loginProcess: Process?
    @ObservationIgnored private var hasBaseline = false

    public convenience init(settings: GitHubSettings) {
        self.init(settings: settings, run: CloudCommand.live)
    }

    init(settings: GitHubSettings, run: @escaping CloudCommand.Run, refreshInterval: TimeInterval = 300, isPractice: Bool = false) {
        self.settings = settings
        self.run = run
        self.refreshInterval = refreshInterval
        self.isPractice = isPractice
    }

    public static func practice() -> GitHubCenter {
        let defaults = UserDefaults(suiteName: "PancakeNotch.preview.github") ?? .standard
        let center = GitHubCenter(settings: GitHubSettings(defaults: defaults), run: { _, _ in nil }, isPractice: true)
        let now = Date.now
        center.pullRequests = [
            GitHubPullRequest(id: "practice-review", number: 214, title: "Move cloud agents onto one search query", repo: "sickpancake/PancakeNotch",
                              author: "octocat", url: URL(string: "https://github.com/sickpancake/PancakeNotch/pull/214")!,
                              isDraft: false, state: .open, review: .required, checks: .passed,
                              updatedAt: now.addingTimeInterval(-25 * 60), needsReview: true),
            GitHubPullRequest(id: "practice-failing", number: 209, title: "Keep the notch open for calendar join", repo: "sickpancake/PancakeNotch",
                              author: "you", url: URL(string: "https://github.com/sickpancake/PancakeNotch/pull/209")!,
                              isDraft: false, state: .open, review: .required, checks: .failed,
                              updatedAt: now.addingTimeInterval(-52 * 60), needsReview: false),
            GitHubPullRequest(id: "practice-draft", number: 206, title: "Sketch compact statistics rings", repo: "sickpancake/PancakeNotch",
                              author: "you", url: URL(string: "https://github.com/sickpancake/PancakeNotch/pull/206")!,
                              isDraft: true, state: .open, review: .none, checks: .running,
                              updatedAt: now.addingTimeInterval(-3 * 3600), needsReview: false),
            GitHubPullRequest(id: "practice-merged", number: 198, title: "Add agenda widgets to Home", repo: "sickpancake/PancakeNotch",
                              author: "you", url: URL(string: "https://github.com/sickpancake/PancakeNotch/pull/198")!,
                              isDraft: false, state: .merged, review: .approved, checks: .passed,
                              updatedAt: now.addingTimeInterval(-2 * 3600), needsReview: false),
        ]
        center.issues = [
            GitHubIssue(id: "practice-issue", number: 98, title: "Track GitHub pull requests and issues in the notch", repo: "sickpancake/PancakeNotch",
                        author: "octocat", url: URL(string: "https://github.com/sickpancake/PancakeNotch/issues/98")!,
                        labels: ["enhancement", "module"], reasons: [.assigned, .mentioned], updatedAt: now.addingTimeInterval(-80 * 60)),
        ]
        center.connection = .signedIn("you")
        center.lastRefresh = now
        center.hasBaseline = true
        return center
    }

    public var attention: GitHubAttention? { pullRequests.attention() }

    /// An empty signed-in practice copy, for snapshots and the app-window example.
    public static func practiceEmpty() -> GitHubCenter {
        let center = practice()
        center.pullRequests = []
        center.issues = []
        return center
    }

    /// A signed-out practice copy, for the Connect state in snapshots.
    public static func practiceSignedOut() -> GitHubCenter {
        let center = practiceEmpty()
        center.connection = .signedOut
        center.lastRefresh = nil
        return center
    }

    public func start() {
        guard !isPractice, loop == nil else { return }
        observe(NSApplication.didBecomeActiveNotification, center: .default)
        observe(NSWorkspace.didWakeNotification, center: NSWorkspace.shared.notificationCenter)
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.performRefresh()
                try? await Task.sleep(for: .seconds(self.refreshInterval))
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
        loginProcess?.terminate()
        loginProcess = nil
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
    }

    /// The open page and compact notch ask when they appear; the regular loop decides the rest.
    public func refresh() {
        guard !isPractice else { return }
        Task { [weak self] in await self?.performRefresh() }
    }

    /// Starts GitHub CLI's device-flow sign-in in the browser. The CLI owns the flow and the token.
    public func connect() {
        guard loginProcess == nil else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let binary = CloudCommand.binary(.gh, home: home) else {
            connection = .missingCLI
            problem = String(localized: "Install the GitHub CLI (gh), then try again.", comment: "GitHub CLI is not installed")
            return
        }
        let process = Process()
        process.executableURL = binary
        process.arguments = ["auth", "login", "--hostname", "github.com", "--git-protocol", "https", "--web", "--clipboard", "--skip-ssh-key"]
        let path = "\(binary.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = ["HOME": home.path, "PATH": path, "GH_PROMPT_DISABLED": "1", "NO_COLOR": "1", "GH_NO_UPDATE_NOTIFIER": "1"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let id = ObjectIdentifier(process)
        process.terminationHandler = { [weak self] ended in
            let status = ended.terminationStatus
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.loginProcess.map({ ObjectIdentifier($0) }) == id else { return }
                    self.loginProcess = nil
                    if status == 0 {
                        self.connection = .notChecked
                        self.refresh()
                    } else {
                        self.connection = .signedOut
                    }
                }
            }
        }
        do {
            try process.run()
            loginProcess = process
            connection = .connecting
            problem = nil
            if let deviceURL = URL(string: "https://github.com/login/device") {
                NSWorkspace.shared.open(deviceURL)
            }
        } catch {
            connection = .unavailable
            problem = String(localized: "GitHub sign-in couldn't start.", comment: "GitHub CLI sign-in could not start")
        }
    }

    public func open(_ url: URL) {
        guard url.scheme == "https", url.host == "github.com" else { return }
        if isPractice {
            openedURLs.append(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// The one write issue #98 allows, and only after its explicit click: rerun failed GitHub Actions jobs.
    public func rerun(_ request: GitHubPullRequest) {
        guard request.state == .open, !request.isDraft, request.checks == .failed, !rerunning.contains(request.id) else { return }
        if isPractice {
            rerunRequests.append(request.id)
            return
        }
        rerunning.insert(request.id)
        Task { [weak self] in
            guard let self else { return }
            defer { self.rerunning.remove(request.id) }
            let number = String(request.number)
            guard let checksOutput = await run(.gh, ["pr", "checks", number, "--repo", request.repo, "--json", "bucket,link"]) else {
                problem = String(localized: "The GitHub CLI isn't installed.", comment: "GitHub CLI missing while rerunning checks")
                return
            }
            guard let runID = Self.failedRunID(in: checksOutput.data) else {
                problem = checksOutput.message.isEmpty
                    ? String(localized: "PancakeNotch couldn't find a failed GitHub Actions run for this pull request.", comment: "No workflow run found to rerun")
                    : checksOutput.message.trimmingCharacters(in: .whitespacesAndNewlines)
                return
            }
            guard let rerunOutput = await run(.gh, ["run", "rerun", runID, "--repo", request.repo, "--failed"]) else {
                problem = String(localized: "The GitHub CLI isn't installed.", comment: "GitHub CLI missing while rerunning checks")
                return
            }
            if rerunOutput.status == 0 {
                problem = nil
                refresh()
            } else {
                problem = rerunOutput.message.isEmpty
                    ? String(localized: "GitHub didn't rerun the checks.", comment: "GitHub rerun failed without details")
                    : rerunOutput.message.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    /// The failing check's browser link holds the workflow run as `/actions/runs/<id>`; other CI has no rerun here.
    static func failedRunID(in data: Data) -> String? {
        struct Check: Decodable { let bucket: String?; let link: String? }
        guard let checks = try? JSONDecoder().decode([Check].self, from: data) else { return nil }
        for check in checks where check.bucket == "fail" {
            guard let link = check.link, let range = link.range(of: "/actions/runs/") else { continue }
            let digits = link[range.upperBound...].prefix(while: \.isNumber)
            if !digits.isEmpty { return String(digits) }
        }
        return nil
    }

    private func observe(_ name: Notification.Name, center: NotificationCenter) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }))
    }

    private func performRefresh() async {
        guard !isRefreshing, settings.isEnabled else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        guard let output = await run(.gh, ["api", "graphql", "-f", "query=\(GitHubGraphQL.query)"]) else {
            connection = .missingCLI
            pullRequests = []
            issues = []
            hasBaseline = false
            problem = String(localized: "Install the GitHub CLI (gh) to track GitHub.", comment: "GitHub CLI is not installed")
            return
        }
        guard output.status == 0 else {
            let message = output.message.lowercased()
            if message.contains("not logged") || message.contains("authentication") || message.contains("401") {
                connection = .signedOut
                pullRequests = []
                issues = []
                hasBaseline = false
            } else {
                connection = .unavailable
            }
            problem = output.message.isEmpty ? String(localized: "GitHub couldn't be reached.", comment: "GitHub request failed without details") : output.message.trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }
        do {
            let beforePulls = Dictionary(uniqueKeysWithValues: pullRequests.map { ($0.id, $0) })
            let beforeIssues = Dictionary(uniqueKeysWithValues: issues.map { ($0.id, $0) })
            let payload = try GitHubGraphQL.payload(from: output.data)
            pullRequests = payload.pullRequests
            issues = payload.issues
            connection = .signedIn(payload.login)
            problem = nil
            lastRefresh = .now
            if hasBaseline {
                announceChanges(beforePulls: beforePulls, beforeIssues: beforeIssues)
            } else {
                hasBaseline = true
            }
        } catch {
            connection = .unavailable
            problem = String(localized: "GitHub answered in a shape PancakeNotch didn't expect.", comment: "GitHub data decoding failed")
        }
    }

    private func announceChanges(beforePulls: [String: GitHubPullRequest], beforeIssues: [String: GitHubIssue]) {
        for request in pullRequests {
            let before = beforePulls[request.id]
            if settings.peekReviewRequested, request.needsReview, before?.needsReview != true {
                onAlert?(GitHubAlert(kind: .reviewRequested, title: request.title, repo: request.repo, number: request.number, url: request.url))
            }
            if settings.peekChecksFailed, !request.needsReview, request.state == .open, !request.isDraft,
               request.checks == .failed, before?.checks != .failed {
                onAlert?(GitHubAlert(kind: .checksFailed, title: request.title, repo: request.repo, number: request.number, url: request.url))
            }
            if settings.peekMerged, request.state == .merged, before?.state == .open {
                onAlert?(GitHubAlert(kind: .merged, title: request.title, repo: request.repo, number: request.number, url: request.url))
            }
        }
        guard settings.peekMentioned else { return }
        for issue in issues where issue.reasons.contains(.mentioned) && beforeIssues[issue.id]?.reasons.contains(.mentioned) != true {
            onAlert?(GitHubAlert(kind: .mentioned, title: issue.title, repo: issue.repo, number: issue.number, url: issue.url))
        }
    }
}
