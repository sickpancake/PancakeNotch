import Foundation

/// Reads a cloud service's agents with a key of the user's (issue #55): Cursor's Cloud Agents API and
/// GitHub's agent tasks API. Read-only, only `api.cursor.com` and `api.github.com`, only GET, and
/// like `DevinCloudAPI` nothing is cached, stored or followed to another host.
struct CloudAccountAPI: Sendable {
    typealias Failure = DevinCloudAPI.Failure

    /// What one read found. `complete` is false when part of it couldn't be read, so a task that's
    /// missing from `tasks` may still run.
    struct Found: Sendable {
        var tasks: [CloudTask] = []
        var complete = true
        /// Cursor's ended runs by id: they never change, so they're asked for once.
        var runs: [String: CursorRun] = [:]
    }

    static let cursor = URL(string: "https://api.cursor.com/v1")!
    static let github = URL(string: "https://api.github.com")!
    /// At most this many pages of 100 are read in one check.
    static let maxPages = 3
    /// At most this many of Cursor's runs are asked for in one check; the rest wait for the next.
    static let maxRuns = 8

    let service: CloudService
    let token: String
    var send: DevinCloudAPI.Send = DevinCloudAPI.ephemeralSend

    /// `runs` are the ended Cursor runs already known and `open` the ids of the tasks shown as still
    /// going; `now` decides which other finished agents are too old to matter.
    func tasks(runs: [String: CursorRun] = [:], open: Set<String> = [], now: Date = .now) async throws(Failure) -> Found {
        switch service {
        case .cursor: try await cursorAgents(known: runs, open: open, now: now)
        case .github: try await gitHubTasks()
        case .codex: throw .unavailable
        }
    }

    // MARK: Cursor

    private func cursorAgents(known: [String: CursorRun], open: Set<String>, now: Date) async throws(Failure) -> Found {
        var agents: [CursorAgent] = []
        var found = Found()
        var cursor: String?
        var unread = false
        found.complete = false
        for _ in 0..<Self.maxPages {
            var url = Self.cursor.appending(path: "agents")
            var query = [URLQueryItem(name: "limit", value: "100"), URLQueryItem(name: "includeArchived", value: "false")]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            url.append(queryItems: query)
            let page = try await get(url, as: CursorAgent.Page.self)
            agents += page.items.compactMap(\.value)
            // A row that didn't read may be an agent that still runs.
            if page.items.contains(where: { $0.value == nil }) { unread = true }
            guard let next = page.nextCursor, !next.isEmpty else { found.complete = !unread; break }
            // More pages, but no new way to reach them: what was read isn't everything.
            guard next != cursor else { break }
            cursor = next
        }
        var asked = 0
        for agent in agents {
            switch agent.status?.uppercased() {
            case "ACTIVE":
                found.tasks.append(agent.task(.working))
            case "IDLE":
                // Idle is finished, failed or cancelled; only its last run tells which.
                let recent = agent.updatedAt.map { now.timeIntervalSince($0) <= AgentsCenter.keepAfterSeen } ?? false
                guard recent || open.contains(agent.id) else { continue }
                guard let id = agent.latestRunId, !id.isEmpty else { found.complete = false; continue }
                var run = known[id]
                if run == nil, asked < Self.maxRuns {
                    asked += 1
                    let url = Self.cursor.appending(path: "agents").appending(path: agent.id).appending(path: "runs").appending(path: id)
                    do { run = try await get(url, as: CursorRun.self) } catch .unavailable {} catch { throw error }
                }
                guard let run, let status = run.agentStatus else { found.complete = false; continue }
                if status.isFinished { found.runs[id] = run }
                found.tasks.append(agent.task(status, run: run))
            case "ARCHIVED":
                continue
            default:
                found.complete = false
            }
        }
        return found
    }

    // MARK: GitHub

    private func gitHubTasks() async throws(Failure) -> Found {
        var found = Found()
        var url = Self.github.appending(path: "agents").appending(path: "tasks")
        // Newest first, so the first page holds everything that runs or just finished.
        url.append(queryItems: [URLQueryItem(name: "per_page", value: "100")])
        let page = try await get(url, as: GitHubAPITask.Page.self)
        found.complete = page.tasks.count < 100 && !page.tasks.contains { $0.value == nil }
        for task in page.tasks.compactMap(\.value) {
            if let task = task.cloudTask { found.tasks.append(task) } else { found.complete = false }
        }
        return found
    }

    // MARK: Asking

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws(Failure) -> T {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(service == .github ? "application/vnd.github+json" : "application/json", forHTTPHeaderField: "Accept")
        if service == .github { request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version") }
        let data: Data, response: URLResponse
        // The error is dropped, not passed on: nothing about the request, and so the key, leaves here.
        do { (data, response) = try await send(request) } catch { throw .unavailable }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: break
        case 401: throw .rejected
        case 403: throw .forbidden
        case 429: throw .slowDown
        default: throw .unavailable
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(CloudDates.decode)
        do { return try decoder.decode(T.self, from: data) } catch { throw .unavailable }
    }
}

/// One agent in Cursor's `GET /v1/agents`: `{"items": [{"id", "name", "status", "url", "updatedAt", "latestRunId"}], "nextCursor"}`.
struct CursorAgent: Decodable, Sendable {
    var id: String
    var name: String?
    var status: String?
    var url: String?
    var createdAt: Date?
    var updatedAt: Date?
    var latestRunId: String?

    struct Page: Decodable {
        var items: [Lossy<CursorAgent>]
        var nextCursor: String?
    }

    func task(_ status: AgentStatus, run: CursorRun? = nil) -> CloudTask {
        let reason: String? = switch status {
        case .failed: String(localized: "Stopped with an error", comment: "A cloud agent's task")
        default: nil
        }
        return CloudTask(id: id, title: name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? CloudService.cursor.name,
                         status: status, reason: reason, started: createdAt, changed: run?.updatedAt ?? updatedAt, byline: reason,
                         pullRequest: run?.git?.branches?.lazy.compactMap { $0.value?.prUrl.flatMap(CloudDates.web) }.first,
                         // Only Cursor's own pages open from its rows.
                         page: url.flatMap(CloudDates.web).flatMap { $0.host()?.lowercased() == "cursor.com" ? $0 : nil })
    }
}

/// An agent's run in Cursor's `GET /v1/agents/{id}/runs/{runId}`.
struct CursorRun: Decodable, Sendable {
    var status: String?
    var updatedAt: Date?
    var git: Git?

    struct Git: Decodable, Sendable { var branches: [Lossy<Branch>]? }
    struct Branch: Decodable, Sendable { var prUrl: String? }

    /// Nil for a status PancakeNotch doesn't know: it's never taken for finished.
    var agentStatus: AgentStatus? {
        switch status?.uppercased() {
        case "CREATING", "RUNNING", "WAITING_FOR_BACKGROUND_WORK": .working
        case "FINISHED": .done
        case "ERROR": .failed
        case "CANCELLED", "EXPIRED": .stopped
        default: nil
        }
    }
}

/// One task in GitHub's `GET /agents/tasks`: `{"tasks": [{"id", "html_url", "name", "state", "created_at", "updated_at"}]}`.
struct GitHubAPITask: Decodable, Sendable {
    var id: String
    var htmlUrl: String?
    var name: String?
    var state: String?
    var createdAt: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, state
        case htmlUrl = "html_url", createdAt = "created_at", updatedAt = "updated_at"
    }

    struct Page: Decodable { var tasks: [Lossy<GitHubAPITask>] }

    /// The same statuses as the GitHub CLI's list; the API names no repository or pull request.
    var cloudTask: CloudTask? {
        guard var task = GitHubAgentTask(id: id, name: name, state: state, createdAt: createdAt, updatedAt: updatedAt).cloudTask else { return nil }
        task.page = htmlUrl.flatMap(CloudDates.web).flatMap { $0.host()?.lowercased() == "github.com" ? $0 : nil }
        return task
    }
}
