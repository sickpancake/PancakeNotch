import Foundation

/// A cloud agent's task as one of the CLI services reports it (issue #55), ready for the Agents list.
struct CloudTask: Equatable, Sendable {
    var id: String
    var title: String
    var status: AgentStatus
    /// A few words on why it waits or stopped ("Waiting for you", "Timed out").
    var reason: String?
    var started: Date?
    var changed: Date?
    /// "sickpancake/PancakeNotch", "PancakeNotch · 3 files": what shows under its name.
    var byline: String?
    var pullRequest: URL?
    /// Its own page on the service.
    var page: URL?

    /// The page a click opens: the pull request once it's finished with one, else its own page.
    var link: URL? { status.isFinished ? (pullRequest ?? page) : page }
}

/// A cloud service PancakeNotch follows after the user turns it on: through its command-line tool,
/// or through its API with a key of the user's that's kept in the Keychain.
public enum CloudService: String, CaseIterable, Sendable {
    /// Grok Build's cloud agents (Cursor's, before the rename), through the Cloud Agents API, still on
    /// `api.cursor.com`, and the user's API key.
    case cursor
    /// Codex cloud tasks, through `codex cloud list` and Codex's own ChatGPT sign-in.
    case codex
    /// GitHub's Copilot coding agent, through `gh agent-task list` and the GitHub CLI's sign-in, or
    /// through GitHub's API with a fine-grained token.
    case github

    public var name: String {
        switch self {
        case .cursor: String(localized: "Grok Build cloud agents", comment: "Grok Build's cloud coding agents, formerly Cursor's")
        case .codex: String(localized: "Codex cloud", comment: "OpenAI's cloud coding agent")
        case .github: String(localized: "GitHub Copilot", comment: "GitHub Copilot's cloud coding agent")
        }
    }

    var tool: AgentTool {
        switch self {
        case .cursor: .cursor
        case .codex: .codex
        case .github: .github
        }
    }

    /// Its command-line tool; Cursor has none that lists cloud agents.
    var program: CloudCommand.Program? {
        switch self {
        case .cursor: nil
        case .codex: .codex
        case .github: .gh
        }
    }

    /// It can be followed with a key of the user's (the only way for Cursor).
    public var takesKey: Bool { keyPrefix != nil }

    var keyPrefix: String? {
        switch self {
        case .cursor: "crsr_"
        case .codex: nil
        case .github: "github_pat_"
        }
    }

    func acceptsKey(_ key: String) -> Bool {
        guard let prefix = keyPrefix, key.hasPrefix(prefix), key.count > prefix.count,
              DevinCloudAPI.isPlausibleKey(key) else { return false }
        return key.dropFirst(prefix.count).utf8.allSatisfy { byte in
            switch byte {
            case 48...57, 65...90, 97...122, 95: true
            case 45: self == .cursor
            default: false
            }
        }
    }

    /// Where the user makes that key.
    public var keyPage: URL? {
        switch self {
        case .cursor: URL(string: "https://grok.com/dashboard/api-keys")
        case .codex: nil
        // Fine-grained tokens, with the form's name filled in.
        case .github: URL(string: "https://github.com/settings/personal-access-tokens/new?name=PancakeNotch")
        }
    }

    /// Who a key is for and who is asked: "Grok Build", not the editor's "Cursor".
    var maker: String { self == .cursor ? "Grok Build" : tool.name }

    var idPrefix: String { "\(rawValue)-cloud:" }

    var keyMaker: CloudKeyMaker? {
        switch self {
        case .cursor: .cursor
        case .codex: nil
        case .github: .github
        }
    }

    var listArguments: [String] {
        switch self {
        case .cursor: []
        case .codex: ["cloud", "list", "--json", "--limit", "20"]
        case .github:
            ["agent-task", "list", "--limit", "30", "--json",
             "id,name,state,repository,createdAt,updatedAt,completedAt,pullRequestNumber,pullRequestUrl,pullRequestState"]
        }
    }

    /// Its tasks from what the tool printed; nil when that isn't the tool's JSON at all.
    func tasks(from data: Data) -> [CloudTask]? {
        switch self {
        case .cursor: nil
        case .codex: CodexCloudTask.tasks(from: data)
        case .github: GitHubAgentTask.tasks(from: data)
        }
    }
}

// MARK: Codex cloud

/// One task in `codex cloud list --json`: `{"tasks": [{"id", "url", "title", "status", "updated_at", ...}]}`.
struct CodexCloudTask: Decodable, Sendable {
    var id: String
    var url: String?
    var title: String?
    var status: String?
    var updatedAt: Date?
    var environmentLabel: String?
    var summary: Summary?

    struct Summary: Decodable, Sendable { var filesChanged: Int? }

    private struct Page: Decodable { var tasks: [Lossy<CodexCloudTask>] }

    static func tasks(from data: Data) -> [CloudTask]? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom(CloudDates.decode)
        guard let page = try? decoder.decode(Page.self, from: data) else { return nil }
        return page.tasks.compactMap(\.value).compactMap(\.cloudTask)
    }

    var cloudTask: CloudTask? {
        let status: AgentStatus, reason: String?
        switch self.status?.lowercased() {
        case "pending": (status, reason) = (.working, nil)
        case "ready": (status, reason) = (.done, nil)
        case "applied": (status, reason) = (.done, String(localized: "Applied", comment: "Codex cloud task: its change was applied on this Mac"))
        case "error": (status, reason) = (.failed, String(localized: "Stopped with an error", comment: "A cloud agent's task"))
        default: return nil
        }
        var byline = environmentLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        if status == .done, let files = summary?.filesChanged, files > 0 {
            byline = [byline, String(localized: "\(files) files changed", comment: "Codex cloud task: the size of its change")]
                .compactMap { $0 }.joined(separator: " · ")
        }
        if let reason { byline = [byline, reason].compactMap { $0 }.joined(separator: " · ") }
        return CloudTask(id: id, title: title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? CloudService.codex.name,
                         status: status, reason: reason, started: nil, changed: updatedAt, byline: byline,
                         page: url.flatMap { CloudLinks.web($0, on: CloudLinks.codex) })
    }
}

// MARK: GitHub coding agent

/// One session in `gh agent-task list --json ...`.
struct GitHubAgentTask: Decodable, Sendable {
    var id: String
    var name: String?
    var state: String?
    var repository: String?
    var createdAt: Date?
    var updatedAt: Date?
    var completedAt: Date?
    var pullRequestNumber: Int?
    var pullRequestUrl: String?
    var pullRequestState: String?

    static func tasks(from data: Data) -> [CloudTask]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(CloudDates.decode)
        guard let items = try? decoder.decode([Lossy<GitHubAgentTask>].self, from: data) else { return nil }
        // The list holds a session per turn; the newest of each pull request stands for it.
        var seen: Set<String> = []
        return items.compactMap(\.value)
            .sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
            .filter { seen.insert($0.pullRequestUrl ?? $0.id).inserted }
            .compactMap(\.cloudTask)
    }

    var cloudTask: CloudTask? {
        let status: AgentStatus, reason: String?
        switch state?.lowercased() {
        case "queued", "in_progress": (status, reason) = (.working, nil)
        case "waiting_for_user": (status, reason) = (.needsYou(.input), String(localized: "Waiting for you", comment: "GitHub coding agent: it asked something"))
        case "completed", "idle": (status, reason) = (.done, nil)
        case "failed": (status, reason) = (.failed, String(localized: "Stopped with an error", comment: "A cloud agent's task"))
        case "timed_out": (status, reason) = (.failed, String(localized: "Timed out", comment: "GitHub coding agent: ran out of time"))
        case "cancelled": (status, reason) = (.stopped, nil)
        default: return nil
        }
        let pr = pullRequestUrl.flatMap { CloudLinks.web($0, on: CloudLinks.github) }
        let label = pullRequestNumber.map { number in
            let name = String(localized: "PR #\(number)", comment: "A pull request and its number")
            guard let state = pullRequestState?.trimmingCharacters(in: .whitespaces).nonEmpty else { return name }
            return "\(name) · \(state.prefix(1).uppercased())\(state.dropFirst().lowercased())"
        }
        let repo = repository?.split(separator: "/").last.map(String.init)?.nonEmpty
        let byline = [repo, status.isFinished ? label : nil, status.needsYou ? nil : reason].compactMap { $0 }.joined(separator: " · ")
        // Its log lives on the pull request's agent page.
        let page = pr.flatMap { URL(string: $0.absoluteString + "/agent-sessions/" + id) } ?? pr
        return CloudTask(id: id, title: name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? CloudService.github.name,
                         status: status, reason: reason, started: createdAt, changed: completedAt ?? updatedAt,
                         byline: byline.nonEmpty, pullRequest: pr, page: page)
    }
}

// MARK: Pull request checks

/// Where a pull request's CI checks stand, from `gh pr checks --json bucket`.
public enum PullRequestChecks: Equatable, Sendable {
    case running, passed, failed

    /// From the checks' buckets ("pass", "fail", "pending", "skipping", "cancel"); nil without checks.
    static func from(_ data: Data) -> PullRequestChecks? {
        struct Check: Decodable { var bucket: String? }
        guard let checks = try? JSONDecoder().decode([Check].self, from: data) else { return nil }
        let buckets = checks.compactMap { $0.bucket?.lowercased() }
        if buckets.contains(where: { $0 == "fail" || $0 == "cancel" }) { return .failed }
        if buckets.contains("pending") { return .running }
        return buckets.contains("pass") ? .passed : nil
    }

    public var label: String {
        switch self {
        case .running: String(localized: "Checks running", comment: "A pull request's CI checks are still running")
        case .passed: String(localized: "Checks passed", comment: "A pull request's CI checks all passed")
        case .failed: String(localized: "Checks failed", comment: "A pull request's CI checks: at least one failed")
        }
    }
}

// MARK: Helpers

/// A list item that may not decode: it's skipped, not the whole list.
struct Lossy<Value: Decodable & Sendable>: Decodable, Sendable {
    var value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

enum CloudDates {
    /// ISO 8601 with or without fractions, or seconds since 1970.
    static func decode(_ decoder: Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        if let seconds = try? container.decode(Double.self) { return Date(timeIntervalSince1970: seconds > 1e11 ? seconds / 1000 : seconds) }
        let text = try container.decode(String.self)
        if let date = try? Date(text, strategy: .iso8601) { return date }
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date: \(text)")
    }

}

/// The services whose keys say whose they are by how they start, so one pasted into the wrong
/// account is caught before it's sent to a service that has no business seeing it.
enum CloudKeyMaker: CaseIterable, Sendable {
    case devin, cursor, github

    var prefixes: [String] {
        switch self {
        case .devin: ["cog_", "apk_"]
        case .cursor: ["crsr_"]
        case .github: ["ghp_", "github_pat_", "gho_", "ghu_", "ghs_", "ghr_"]
        }
    }

    var name: String {
        switch self {
        case .devin: AgentTool.devin.name
        case .cursor: CloudService.cursor.maker
        case .github: String(localized: "GitHub", comment: "The service, as in 'a GitHub token'")
        }
    }

    /// Nil when the prefix does not identify a known service.
    static func of(_ key: String) -> CloudKeyMaker? {
        allCases.first { $0.prefixes.contains(where: key.hasPrefix) }
    }
}

/// Where a click on a cloud agent's row may go. The addresses come from a service's answer, so only
/// an https page on a site that's expected opens: the service's own, or one known to host pull requests.
enum CloudLinks {
    /// Grok Build's dashboard is on grok.com; agents' own pages are still on cursor.com.
    static let cursor = ["cursor.com", "grok.com"]
    static let codex = ["chatgpt.com", "openai.com"]
    static let github = ["github.com"]
    static let devin = ["devin.ai"]
    /// shortcut: a self-hosted Git server's pull request doesn't open (the row opens the agent's own
    /// page instead); upgrade to asking the user when someone needs one.
    static let repositories = ["github.com", "gitlab.com", "bitbucket.org", "dev.azure.com"]

    /// `text` as a URL when it's https on one of `sites` or a subdomain of one.
    static func web(_ text: String, on sites: [String]) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.user == nil,
              let host = url.host()?.lowercased(), sites.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) else { return nil }
        return url
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
