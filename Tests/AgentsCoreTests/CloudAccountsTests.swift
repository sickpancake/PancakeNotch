import Foundation
import Testing
@testable import AgentsCore

/// Cursor's cloud agents and GitHub Copilot followed with a key of the user's (issue #55).
@MainActor
struct CloudAccountsTests {
    /// Answers like the services' APIs: the JSON given for a path; keeps the requests.
    final class FakeAPI: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [String: (status: Int, json: String, headers: [String: String])] = [:]
        private var _requests: [URLRequest] = []
        private var held: String?
        private var waiting: [CheckedContinuation<Void, Never>] = []
        var isOffline = false
        var requests: [URLRequest] { lock.withLock { _requests } }
        var paths: [String] { requests.map { $0.url?.path() ?? "" } }

        func answer(_ path: String, _ json: String, status: Int = 200, headers: [String: String] = [:]) {
            lock.withLock { answers[path] = (status, json, headers) }
        }

        /// Answers to `path` wait for `release()`, as a slow service's would.
        func hold(_ path: String) { lock.withLock { held = path } }

        /// Returns once a request is waiting.
        func arrived() async {
            while lock.withLock({ waiting.isEmpty }) { try? await Task.sleep(for: .milliseconds(2)) }
        }

        func release() {
            let waiting = lock.withLock {
                held = nil
                defer { self.waiting = [] }
                return self.waiting
            }
            for continuation in waiting { continuation.resume() }
        }

        var send: DevinCloudAPI.Send {
            { [self] request in
                let path = request.url?.path() ?? ""
                let answer = try lock.withLock {
                    _requests.append(request)
                    if isOffline { throw URLError(.notConnectedToInternet) }
                    return answers[path] ?? (404, "{}", [:])
                }
                await withCheckedContinuation { continuation in
                    let waits = lock.withLock {
                        guard held == path else { return false }
                        waiting.append(continuation)
                        return true
                    }
                    if !waits { continuation.resume() }
                }
                return (Data(answer.json.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!)
            }
        }
    }

    /// A Keychain that can't be read, written or cleared (locked, or denied).
    struct BrokenStore: DevinTokenStore {
        struct Locked: Error {}
        func read() throws -> String? { throw Locked() }
        func save(_ token: String) -> Bool { false }
        func delete() -> Bool { false }
    }

    /// Answers every request with a redirect to `target`, and counts the requests: stands in for
    /// the network under a real `URLSession`.
    final class Redirecting: URLProtocol, @unchecked Sendable {
        private static let lock = NSLock()
        nonisolated(unsafe) private static var _seen: [URL] = []
        nonisolated(unsafe) private static var _target = URL(string: "https://api.cursor.com/elsewhere")!
        static var seen: [URL] { lock.withLock { _seen } }
        static func redirect(to target: URL) { lock.withLock { _target = target; _seen = [] } }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            guard let url = request.url else { return }
            let (target, first) = Self.lock.withLock {
                Self._seen.append(url)
                return (Self._target, Self._seen.count == 1)
            }
            guard first else {
                // The redirect was followed: the key went where it was sent.
                client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target.absoluteString])!
            var next = URLRequest(url: target)
            next.setValue(request.value(forHTTPHeaderField: "Authorization"), forHTTPHeaderField: "Authorization")
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            // For a session that doesn't follow it, the redirect is the whole answer.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private let key = "crsr_0123456789abcdef"
    private let token = "github_pat_0123456789abcdef"
    private func stamp(_ ago: TimeInterval = 0) -> String { Date(timeIntervalSinceNow: -ago).ISO8601Format() }
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "CloudAccountsTests.\(UUID().uuidString)")! }

    private func cloud(_ api: FakeAPI, defaults: UserDefaults? = nil, store: DevinCloudTests.MemoryStore = .init(),
                       tools: CloudAgentsTests.FakeTools = .init()) -> CloudAgents {
        CloudAgents(defaults: defaults ?? self.defaults(), run: tools.run, send: api.send, store: { _ in store })
    }

    // MARK: Reading the APIs

    @Test func cursorAgentsTakeTheirStatusFromTheLastRun() async throws {
        let api = FakeAPI()
        api.answer("/v1/agents", """
        {"items": [
          {"id": "bc-1", "name": "Add README", "status": "ACTIVE", "url": "https://cursor.com/agents/bc-1", "updatedAt": "\(stamp())", "latestRunId": "run-1"},
          {"id": "bc-2", "name": "Fix login", "status": "IDLE", "url": "https://evil.example/agents/bc-2", "updatedAt": "\(stamp())", "latestRunId": "run-2"},
          {"id": "bc-3", "status": "IDLE", "updatedAt": "\(stamp())", "latestRunId": "run-3"},
          {"id": "bc-4", "status": "IDLE", "updatedAt": "\(stamp(86400))", "latestRunId": "run-4"},
          {"id": "bc-5", "status": "ARCHIVED", "updatedAt": "\(stamp())"}
        ]}
        """)
        api.answer("/v1/agents/bc-2/runs/run-2", #"{"id": "run-2", "status": "FINISHED", "git": {"branches": [{"repoUrl": "github.com/me/app", "prUrl": "http://github.com/me/app/pull/1"}, {"prUrl": "https://github.com/me/app/pull/2"}]}}"#)
        api.answer("/v1/agents/bc-3/runs/run-3", #"{"id": "run-3", "status": "ERROR"}"#)
        let found = try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks()
        #expect(found.complete)
        #expect(found.tasks.map(\.id) == ["bc-1", "bc-2", "bc-3"])
        #expect(found.tasks.map(\.status) == [.working, .done, .failed])
        #expect(found.tasks[0].page?.absoluteString == "https://cursor.com/agents/bc-1")
        // Only an https page on cursor.com opens, and only an https pull request.
        #expect(found.tasks[1].page == nil)
        #expect(found.tasks[1].pullRequest?.absoluteString == "https://github.com/me/app/pull/2")
        #expect(found.tasks[2].title == "Grok Build cloud agents")
        // A working agent's run isn't asked for, nor one that finished long ago; ended runs are kept.
        #expect(api.paths == ["/v1/agents", "/v1/agents/bc-2/runs/run-2", "/v1/agents/bc-3/runs/run-3"])
        #expect(Set(found.runs.keys) == ["run-2", "run-3"])

        let again = try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks(runs: found.runs)
        #expect(again.tasks.map(\.status) == [.working, .done, .failed])
        #expect(api.paths.count == 4)
    }

    @Test func everyRequestIsAReadOverHTTPSToTheServiceWithTheKey() async throws {
        let api = FakeAPI()
        api.answer("/v1/agents", #"{"items": []}"#)
        api.answer("/agents/tasks", #"{"tasks": []}"#)
        _ = try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks()
        _ = try await CloudAccountAPI(service: .github, token: token, send: api.send).tasks()
        #expect(api.requests.map { $0.url?.scheme } == ["https", "https"])
        #expect(api.requests.map { $0.url?.host() } == ["api.cursor.com", "api.github.com"])
        #expect(api.requests.allSatisfy { ($0.httpMethod ?? "GET") == "GET" && $0.httpBody == nil })
        #expect(api.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer \(key)", "Bearer \(token)"])
        #expect(api.requests.allSatisfy { $0.url?.absoluteString.contains(key) == false && $0.url?.absoluteString.contains(token) == false })
    }

    @Test func whatCursorDoesNotSayIsNeverTakenForFinished() async throws {
        let api = FakeAPI()
        api.answer("/v1/agents", """
        {"items": [
          {"id": "bc-1", "status": "IDLE", "updatedAt": "\(stamp())", "latestRunId": "run-1"},
          {"id": "bc-2", "status": "IDLE", "updatedAt": "\(stamp())", "latestRunId": "run-2"},
          {"id": "bc-3", "status": "SOMETHING_NEW", "updatedAt": "\(stamp())"},
          {"name": "no id"}
        ]}
        """)
        // One run doesn't answer and the other has a status that's new.
        api.answer("/v1/agents/bc-2/runs/run-2", #"{"status": "PAUSED"}"#)
        let found = try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks()
        #expect(found.tasks.isEmpty)
        #expect(!found.complete)

        // More pages that can't be reached: not everything, and the asking ends.
        api.answer("/v1/agents", #"{"items": [], "nextCursor": "more"}"#)
        #expect(try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks().complete == false)
        #expect(api.paths.filter { $0 == "/v1/agents" }.count == 3)
    }

    /// The example answer in GitHub's docs for `GET /agents/tasks` (API version 2026-03-10), as is.
    @Test func gitHubsDocumentedListAnswerReadsAsATask() async throws {
        let api = FakeAPI()
        api.answer("/agents/tasks", """
        {"tasks": [{
          "id": "a1b2c3d4-e5f6-7890-abcd-ef1234567890", "name": "Fix the login button on the homepage",
          "creator": {"id": 1}, "creator_type": "user", "owner": {"id": 1}, "repository": {"id": 1296269},
          "state": "completed", "session_count": 1,
          "artifacts": [{"provider": "github", "type": "pull", "data": {"id": 42}}],
          "archived_at": null, "created_at": "2025-01-01T00:00:00Z", "updated_at": "2025-01-01T01:00:00Z"
        }]}
        """)
        let found = try await CloudAccountAPI(service: .github, token: token, send: api.send).tasks()
        #expect(found.complete)
        #expect(found.tasks.map(\.id) == ["a1b2c3d4-e5f6-7890-abcd-ef1234567890"])
        #expect(found.tasks.first?.title == "Fix the login button on the homepage")
        #expect(found.tasks.first?.status == .done)
        #expect(found.tasks.first?.changed == Date(timeIntervalSince1970: 1_735_693_200))
        #expect(api.requests.first?.url?.absoluteString == "https://api.github.com/agents/tasks?per_page=100")
        #expect(api.requests.first?.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2026-03-10")
    }

    @Test func anOversizedAnswerIsNotReadAndExtraRowsAreLeftOut() async throws {
        let api = FakeAPI()
        api.answer("/agents/tasks", #"{"tasks": [], "pad": ""# + String(repeating: "a", count: 4_000_000) + #""}"#)
        await #expect(throws: CloudAccountAPI.Failure.unavailable) { try await CloudAccountAPI(service: .github, token: token, send: api.send).tasks() }
        let rows = (0..<150).map { #"{"id": "t\#($0)", "state": "in_progress"}"# }.joined(separator: ",")
        api.answer("/agents/tasks", #"{"tasks": [\#(rows)]}"#)
        let found = try await CloudAccountAPI(service: .github, token: token, send: api.send).tasks()
        #expect(found.tasks.count == 100)
        #expect(!found.complete)
    }

    @Test func gitHubTasksMapLikeTheCLIsAndOnlyOpenGitHub() async throws {
        let api = FakeAPI()
        api.answer("/agents/tasks", """
        {"tasks": [
          {"id": "t1", "name": "Add a dark mode", "state": "waiting_for_user", "html_url": "https://github.com/me/app/tasks/t1", "created_at": "\(stamp())"},
          {"id": "t2", "state": "in_progress", "html_url": "https://github.com.evil.example/t2"},
          {"id": "t3", "state": "timed_out"},
          {"id": "t4", "state": "brand_new"}
        ]}
        """)
        let found = try await CloudAccountAPI(service: .github, token: token, send: api.send).tasks()
        #expect(found.tasks.map(\.id) == ["t1", "t2", "t3"])
        #expect(found.tasks.map(\.status) == [.needsYou(.input), .working, .failed])
        #expect(found.tasks[0].page?.absoluteString == "https://github.com/me/app/tasks/t1")
        #expect(found.tasks[1].page == nil)
        // A state that's new may be a task that still runs.
        #expect(!found.complete)
        #expect(api.requests.first?.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
    }

    @Test func failuresTellATurnedDownKeyFromAServiceThatCannotBeReached() async {
        let api = FakeAPI()
        func failure() async -> CloudAccountAPI.Failure? {
            do { _ = try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks(); return nil } catch { return error }
        }
        for (status, expected) in [(401, CloudAccountAPI.Failure.rejected), (403, .forbidden), (429, .slowDown(until: nil)), (500, .unavailable), (302, .unavailable)] {
            api.answer("/v1/agents", "{}", status: status)
            #expect(await failure() == expected)
        }
        api.answer("/v1/agents", "<html>", status: 200)
        #expect(await failure() == .unavailable)
        api.isOffline = true
        #expect(await failure() == .unavailable)
    }

    @Test func aKeyMustBeAbleToGoInAHeader() {
        #expect(DevinCloudAPI.isPlausibleKey("key_0123456789abcdef"))
        #expect(!DevinCloudAPI.isPlausibleKey("short"))
        #expect(!DevinCloudAPI.isPlausibleKey("key_0123456789\r\nX-Evil: 1"))
        #expect(!DevinCloudAPI.isPlausibleKey("key 0123456789abcdef"))
        #expect(!DevinCloudAPI.isPlausibleKey("key_0123456789abcdé"))
        #expect(!DevinCloudAPI.isPlausibleKey(String(repeating: "a", count: 513)))
    }

    // MARK: Connecting

    @Test func connectingKeepsTheKeyInTheKeychainOnly() async throws {
        let api = FakeAPI(), store = DevinCloudTests.MemoryStore(), saved = defaults()
        api.answer("/v1/agents", """
        {"items": [{"id": "bc-1", "name": "Add README", "status": "ACTIVE", "url": "https://cursor.com/agents/bc-1", "updatedAt": "\(stamp())"}]}
        """)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api, defaults: saved, store: store)
        cloud.follow(agents: agents)
        await cloud.settle()
        #expect(api.requests.isEmpty)

        #expect(await cloud.connect(.cursor, key: "  \(key)\n") == nil)
        await cloud.settle()
        #expect(store.read() == key)
        #expect(cloud.state(.cursor) == .on)
        #expect(cloud.keyed == [.cursor])
        let thread = try #require(agents.thread("cursor-cloud:bc-1"))
        #expect(thread.status == .working)
        #expect(thread.tool == .cursor)
        #expect(thread.isCloud)
        #expect(cloud.hasScheduledCheck)
        // Nothing of the key is in the preferences, and the problems never quote it.
        #expect(saved.dictionaryRepresentation().values.allSatisfy { !"\($0)".contains(key) })

        // The next launch finds the key in the Keychain.
        let next = self.cloud(api, defaults: saved, store: store)
        #expect(next.state(.cursor) == .on)
        #expect(next.keyed == [.cursor])

        cloud.turnOff(.cursor)
        #expect(store.read() == nil)
        #expect(cloud.keyed.isEmpty)
        #expect(agents.thread("cursor-cloud:bc-1") == nil)
        #expect(!cloud.hasScheduledCheck)
    }

    @Test func aKeyThatIsTurnedDownOrCannotBeCheckedIsNotKept() async {
        let api = FakeAPI(), store = DevinCloudTests.MemoryStore()
        let cloud = cloud(api, store: store)
        #expect(await cloud.connect(.cursor, key: "nope") != nil)
        #expect(await cloud.connect(.codex, key: key) != nil)
        #expect(api.requests.isEmpty)

        api.answer("/v1/agents", "{}", status: 401)
        let rejected = await cloud.connect(.cursor, key: key)
        #expect(rejected == CloudAgents.turnedDown(.cursor, .rejected))
        api.isOffline = true
        #expect(await cloud.connect(.cursor, key: key) == CloudAgents.unreachable(.cursor))
        api.isOffline = false
        api.answer("/agents/tasks", "{}", status: 403)
        #expect(await cloud.connect(.github, key: token) == CloudAgents.turnedDown(.github, .forbidden))

        #expect(store.read() == nil)
        #expect(cloud.keyed.isEmpty)
        #expect(cloud.state(.cursor) == .off)
        #expect(cloud.problems.values.allSatisfy { !$0.contains(key) })
        // Without a key Cursor can't be turned on at all.
        #expect(await cloud.turnOn(.cursor) == CloudAgents.missing(.cursor))
    }

    // MARK: Following

    @Test func aReadThatFailsOrIsPartialNeverEndsATask() async throws {
        let api = FakeAPI()
        let working = """
        {"items": [{"id": "bc-1", "name": "Add README", "status": "ACTIVE", "updatedAt": "\(stamp())", "latestRunId": "run-1"}]}
        """
        api.answer("/v1/agents", working)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api)
        cloud.follow(agents: agents)
        #expect(await cloud.connect(.cursor, key: key) == nil)
        await cloud.settle()
        #expect(agents.thread("cursor-cloud:bc-1")?.status == .working)

        // Offline or a server error: the row stays, and it's tried again later.
        for status in [0, 500] {
            api.isOffline = status == 0
            api.answer("/v1/agents", "{}", status: status)
            cloud.check()
            await cloud.settle()
            #expect(agents.thread("cursor-cloud:bc-1")?.status == .working)
            #expect(cloud.state(.cursor) == .on)
            #expect(cloud.problems[.cursor] == CloudAgents.unreachable(.cursor))
            #expect(cloud.hasScheduledCheck)
        }
        api.isOffline = false

        // Idle, but its run doesn't answer: still not finished. The run is asked for though it's old.
        api.answer("/v1/agents", """
        {"items": [{"id": "bc-1", "name": "Add README", "status": "IDLE", "updatedAt": "\(stamp(86400))", "latestRunId": "run-1"}]}
        """)
        cloud.check()
        await cloud.settle()
        #expect(api.paths.last == "/v1/agents/bc-1/runs/run-1")
        #expect(agents.thread("cursor-cloud:bc-1")?.status == .working)
        #expect(cloud.problems[.cursor] == nil)
        #expect(cloud.hasScheduledCheck)

        // A list that isn't all of it, without the agent: still not finished.
        api.answer("/v1/agents", #"{"items": [{"status": "ACTIVE"}]}"#)
        cloud.check()
        await cloud.settle()
        #expect(agents.thread("cursor-cloud:bc-1")?.status == .working)

        // Its run says so: done, with its pull request.
        api.answer("/v1/agents", """
        {"items": [{"id": "bc-1", "name": "Add README", "status": "IDLE", "updatedAt": "\(stamp())", "latestRunId": "run-1"}]}
        """)
        api.answer("/v1/agents/bc-1/runs/run-1", #"{"status": "FINISHED", "git": {"branches": [{"prUrl": "https://github.com/me/app/pull/7"}]}}"#)
        cloud.check()
        await cloud.settle()
        let thread = try #require(agents.thread("cursor-cloud:bc-1"))
        #expect(thread.status == .done)
        #expect(thread.pullRequest?.absoluteString == "https://github.com/me/app/pull/7")
        #expect(!cloud.hasScheduledCheck)
    }

    @Test func aKeyTurnedDownLaterDropsTheRowsAndSaysSo() async {
        let api = FakeAPI(), store = DevinCloudTests.MemoryStore()
        api.answer("/agents/tasks", #"{"tasks": [{"id": "t1", "name": "Speed up CI", "state": "in_progress"}]}"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let tools = CloudAgentsTests.FakeTools()
        let cloud = cloud(api, store: store, tools: tools)
        cloud.follow(agents: agents)
        #expect(await cloud.connect(.github, key: token) == nil)
        await cloud.settle()
        #expect(agents.thread("github-cloud:t1")?.status == .working)
        #expect(cloud.listed[.github] == 1)
        // With a token the GitHub CLI isn't asked for the list.
        #expect(!tools.runs.contains { $0.prefix(2) == ["gh", "agent-task"] })

        api.answer("/agents/tasks", "{}", status: 401)
        cloud.check()
        await cloud.settle()
        #expect(cloud.state(.github) == .unavailable)
        #expect(cloud.problems[.github] == CloudAgents.turnedDown(.github, .rejected))
        #expect(agents.thread("github-cloud:t1") == nil)
        // An expired token is said in the Agents list, and the row goes once a key works again.
        #expect(agents.thread("github-cloud:account")?.status == .failed)
        #expect(agents.thread("github-cloud:account")?.title == CloudAgents.turnedDown(.github, .rejected))
        #expect(cloud.hasScheduledCheck)
        // The key stays in the Keychain until Disconnect.
        #expect(store.read() == token)
        api.answer("/agents/tasks", #"{"tasks": []}"#)
        cloud.check()
        await cloud.settle()
        #expect(cloud.state(.github) == .on)
        #expect(agents.thread("github-cloud:account") == nil)
    }

    // MARK: Slow down

    @Test func aThrottledAnswerIsNotAKeyWithoutTheRight() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func throttled(_ headers: [String: String]) -> CloudAccountAPI.Failure? {
            CloudAccountAPI.throttled(HTTPURLResponse(url: CloudAccountAPI.github, statusCode: 403, httpVersion: nil, headerFields: headers)!, now: now)
        }
        #expect(throttled([:]) == nil)
        #expect(throttled(["X-RateLimit-Remaining": "12"]) == nil)
        #expect(throttled(["Retry-After": "120"]) == .slowDown(until: now.addingTimeInterval(120)))
        #expect(throttled(["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1800000900"]) == .slowDown(until: now.addingTimeInterval(900)))
        // Never sooner than a minute nor later than an hour, whatever the service says.
        #expect(throttled(["Retry-After": "0"]) == .slowDown(until: now.addingTimeInterval(60)))
        #expect(throttled(["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1900000000"]) == .slowDown(until: now.addingTimeInterval(3600)))
        #expect(throttled(["x-ratelimit-remaining": "0"]) == .slowDown(until: now.addingTimeInterval(60)))
        // "nan" and "inf" read as numbers: never a wait that isn't one (it would stop the app).
        for odd in ["nan", "inf", "-inf", "1e999"] {
            #expect(throttled(["Retry-After": odd]) == .slowDown(until: now.addingTimeInterval(60)))
            #expect(throttled(["x-ratelimit-remaining": "0", "x-ratelimit-reset": odd]) == .slowDown(until: now.addingTimeInterval(60)))
        }
    }

    @Test func aThrottledServiceKeepsItsRowsAndIsLeftAloneWhileTheOthersAreAsked() async {
        let api = FakeAPI()
        api.answer("/v1/agents", #"{"items": [{"id": "bc-1", "status": "ACTIVE"}]}"#)
        api.answer("/agents/tasks", #"{"tasks": [{"id": "t1", "name": "Speed up CI", "state": "in_progress"}]}"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api)
        cloud.follow(agents: agents)
        #expect(await cloud.connect(.cursor, key: key) == nil)
        #expect(await cloud.connect(.github, key: token) == nil)
        await cloud.settle()

        // GitHub throttles with a 403: not "that token can't read agent tasks", and the row stays.
        api.answer("/agents/tasks", "{}", status: 403, headers: ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "\(Int(Date().timeIntervalSince1970) + 900)"])
        cloud.check()
        await cloud.settle()
        #expect(cloud.state(.github) == .on)
        #expect(cloud.problems[.github] == CloudAgents.unreachable(.github))
        #expect(agents.thread("github-cloud:t1")?.status == .working)

        // Cursor's working agent brings the next check sooner; GitHub isn't asked before its time.
        let asked = api.paths.filter { $0 == "/agents/tasks" }.count
        let cursor = api.paths.filter { $0 == "/v1/agents" }.count
        cloud.check()
        await cloud.settle()
        #expect(api.paths.filter { $0 == "/agents/tasks" }.count == asked)
        #expect(api.paths.filter { $0 == "/v1/agents" }.count == cursor + 1)
        #expect(agents.thread("github-cloud:t1")?.status == .working)
        #expect(cloud.hasScheduledCheck)

        // Connecting again asks at once.
        api.answer("/agents/tasks", #"{"tasks": []}"#)
        #expect(await cloud.connect(.github, key: token) == nil)
    }

    // MARK: Accounts that change meanwhile

    @Test func disconnectingOneAccountMidCheckKeepsFollowingTheOthers() async {
        let api = FakeAPI()
        api.answer("/v1/agents", #"{"items": [{"id": "bc-1", "status": "ACTIVE"}]}"#)
        api.answer("/agents/tasks", #"{"tasks": [{"id": "t1", "name": "Speed up CI", "state": "in_progress"}]}"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api)
        cloud.follow(agents: agents)
        #expect(await cloud.connect(.cursor, key: key) == nil)
        #expect(await cloud.connect(.github, key: token) == nil)
        await cloud.settle()
        #expect(agents.thread("cursor-cloud:bc-1") != nil)

        // Cursor is slow to answer, and is disconnected before it does.
        api.answer("/agents/tasks", #"{"tasks": [{"id": "t1", "name": "Speed up CI", "state": "waiting_for_user"}]}"#)
        api.hold("/v1/agents")
        cloud.check()
        await api.arrived()
        cloud.turnOff(.cursor)
        api.release()
        await cloud.settle()

        // Its late answer shows nothing, and GitHub was still read and is looked at again.
        #expect(agents.thread("cursor-cloud:bc-1") == nil)
        #expect(cloud.state(.cursor) == .off)
        #expect(agents.thread("github-cloud:t1")?.status == .needsYou(.input))
        #expect(cloud.hasScheduledCheck)
    }

    @Test func cancellingAConnectSavesNothingEvenWhenTheKeyIsGood() async {
        let api = FakeAPI(), store = DevinCloudTests.MemoryStore(), saved = defaults()
        api.answer("/v1/agents", #"{"items": [{"id": "bc-1", "status": "ACTIVE"}]}"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api, defaults: saved, store: store)
        cloud.follow(agents: agents)

        api.hold("/v1/agents")
        let connecting = Task { await cloud.connect(.cursor, key: key) }
        await api.arrived()
        #expect(cloud.state(.cursor) == .checking)
        cloud.cancelConnect(.cursor)
        #expect(cloud.state(.cursor) == .off)
        api.release()

        #expect(await connecting.value == nil)
        await cloud.settle()
        #expect(store.read() == nil)
        #expect(cloud.keyed.isEmpty)
        #expect(cloud.state(.cursor) == .off)
        #expect(agents.thread("cursor-cloud:bc-1") == nil)
        #expect(!self.cloud(api, defaults: saved, store: store).isOn(.cursor))
    }

    // MARK: The Keychain and the chosen sign-in

    @Test func aKeyThatCannotBeReadNeverBecomesTheCommandLineSignIn() async {
        let api = FakeAPI(), saved = defaults(), tools = CloudAgentsTests.FakeTools()
        api.answer("/agents/tasks", #"{"tasks": [{"id": "t1", "name": "Speed up CI", "state": "in_progress"}]}"#)
        api.answer("/v1/agents", """
        {"items": [{"id": "bc-1", "status": "IDLE", "updatedAt": "\(stamp())", "latestRunId": "run-1"}]}
        """)
        api.answer("/v1/agents/bc-1/runs/run-1", #"{"status": "FINISHED", "git": {"branches": [{"prUrl": "https://github.com/me/app/pull/7"}]}}"#)
        // Someone else's sign-in is in the GitHub CLI.
        tools.answer("gh agent-task list", #"[{"id": "other", "name": "Not mine", "state": "in_progress"}]"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let first = cloud(api, defaults: saved, tools: tools)
        first.follow(agents: agents)
        #expect(await first.connect(.github, key: token) == nil)
        #expect(await first.connect(.cursor, key: key) == nil)
        await first.settle()
        // With a token, nothing runs under the GitHub CLI's sign-in: not the list, not a pull request's checks.
        #expect(agents.thread("cursor-cloud:bc-1")?.pullRequest != nil)
        #expect(tools.runs.isEmpty)
        first.follow(agents: nil)

        // The next launch can't read the Keychain: said, and still nothing from the GitHub CLI.
        let next = CloudAgents(defaults: saved, run: tools.run, send: api.send, store: { _ in BrokenStore() })
        #expect(next.keyed == [.cursor, .github])
        next.follow(agents: agents)
        await next.settle()
        #expect(next.state(.github) == .unavailable)
        #expect(next.problems[.github] == CloudAgents.keyUnreadable)
        #expect(agents.thread("github-cloud:other") == nil)
        #expect(agents.thread("github-cloud:t1") == nil)
        #expect(tools.runs.isEmpty)
        #expect(await next.turnOn(.github) == CloudAgents.keyUnreadable)

        // Disconnect stops following, and says the key is still there.
        #expect(next.turnOff(.github) == DevinCloud.keyRemains(CloudService.github.name))
        #expect(next.state(.github) == .off)
        #expect(!next.keyed.contains(.github))
        // Only now, chosen by the user, is the GitHub CLI used.
        #expect(await next.turnOn(.github) == nil)
        await next.settle()
        #expect(agents.thread("github-cloud:other") != nil)
    }

    @Test func aSignInStillBeingCheckedIsNeverSaved() async {
        let api = FakeAPI(), store = DevinCloudTests.MemoryStore(), saved = defaults(), tools = CloudAgentsTests.FakeTools()
        api.answer("/v1/agents", #"{"items": []}"#)
        api.answer("/agents/tasks", #"{"tasks": []}"#)
        // Someone else's sign-in is in the GitHub CLI.
        tools.answer("gh agent-task list", #"[{"id": "other", "name": "Not mine", "state": "in_progress"}]"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api, defaults: saved, store: store, tools: tools)
        cloud.follow(agents: agents)

        // While GitHub checks a token, another account is connected, which saves the accounts.
        api.hold("/agents/tasks")
        let connecting = Task { await cloud.connect(.github, key: token) }
        await api.arrived()
        #expect(await cloud.connect(.cursor, key: key) == nil)
        await cloud.settle()
        #expect(!self.cloud(api, defaults: saved, store: store, tools: tools).isOn(.github))

        // Cancelled: Copilot is off, now and after a relaunch, and the GitHub CLI was never run.
        cloud.cancelConnect(.github)
        api.release()
        #expect(await connecting.value == nil)
        #expect(cloud.state(.github) == .off)

        // The same when the token is turned down instead.
        api.answer("/agents/tasks", "{}", status: 401)
        api.hold("/agents/tasks")
        let failing = Task { await cloud.connect(.github, key: token) }
        await api.arrived()
        cloud.turnOff(.cursor)
        #expect(await cloud.connect(.cursor, key: key) == nil)
        api.release()
        #expect(await failing.value == CloudAgents.turnedDown(.github, .rejected))
        #expect(cloud.state(.github) == .off)

        cloud.check()
        await cloud.settle()
        let next = self.cloud(api, defaults: saved, store: store, tools: tools)
        #expect(!next.isOn(.github))
        #expect(next.keyed == [.cursor])
        next.follow(agents: agents)
        await next.settle()
        #expect(tools.runs.isEmpty)
        #expect(agents.thread("github-cloud:other") == nil)
    }

    @Test func nothingMoreIsAskedForAnAccountDisconnectedMidCheck() async {
        let api = FakeAPI(), tools = CloudAgentsTests.FakeTools()
        // Cursor has a second page and a run to read after the first answer.
        api.answer("/v1/agents", """
        {"items": [{"id": "bc-1", "status": "IDLE", "updatedAt": "\(stamp())", "latestRunId": "run-1"}], "nextCursor": "page-2"}
        """)
        api.answer("/v1/agents/bc-1/runs/run-1", #"{"status": "FINISHED"}"#)
        tools.answer("codex cloud list", #"{"tasks": [{"id": "t1", "title": "Add CSV export", "status": "pending"}]}"#)
        tools.answer("gh agent-task list", #"[{"id": "s1", "name": "Fix it", "state": "in_progress"}]"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api, tools: tools)
        cloud.follow(agents: agents)
        #expect(await cloud.connect(.cursor, key: key) == nil)
        #expect(await cloud.turnOn(.codex) == nil)
        #expect(await cloud.turnOn(.github) == nil)
        await cloud.settle()

        // Cursor's first answer is slow; meanwhile Cursor and Copilot are both turned off.
        api.hold("/v1/agents")
        cloud.check()
        await api.arrived()
        let asked = api.paths.count, ran = tools.runs.filter { $0.first == "gh" }.count, codex = tools.runs.filter { $0.first == "codex" }.count
        cloud.turnOff(.cursor)
        cloud.turnOff(.github)
        api.release()
        await cloud.settle()

        // No second page and no run with the old key, and the GitHub CLI isn't started; Codex carries on.
        #expect(api.paths.count == asked)
        #expect(tools.runs.filter { $0.first == "gh" }.count == ran)
        #expect(tools.runs.filter { $0.first == "codex" }.count == codex + 1)
        #expect(agents.thread("github-cloud:s1") == nil)
        #expect(agents.thread("codex-cloud:t1") != nil)
        #expect(cloud.hasScheduledCheck)
    }

    // MARK: A key pasted into the wrong account

    @Test func aKeyThatIsPlainlyAnotherServicesIsNeverSent() async {
        let api = FakeAPI(), store = DevinCloudTests.MemoryStore()
        let cloud = cloud(api, store: store)
        for other in ["ghp_0123456789abcdef0123", "github_pat_0123456789abcdef", "gho_0123456789abcdef0123"] {
            #expect(await cloud.connect(.cursor, key: other) == CloudAgents.belongsElsewhere(.github, not: "Grok Build"))
        }
        #expect(await cloud.connect(.cursor, key: "cog_0123456789abcdef") == CloudAgents.belongsElsewhere(.devin, not: "Grok Build"))
        #expect(await cloud.connect(.github, key: key) == CloudAgents.belongsElsewhere(.cursor, not: "GitHub Copilot"))
        #expect(await cloud.connect(.github, key: "apk_user_0123456789") == CloudAgents.belongsElsewhere(.devin, not: "GitHub Copilot"))
        for other in ["unknown_0123456789abcdef", "key_0123456789abcdef"] {
            #expect(await cloud.connect(.cursor, key: other)?.contains("crsr_") == true)
            #expect(await cloud.connect(.github, key: other)?.contains("github_pat_") == true)
        }
        #expect(await cloud.connect(.github, key: "ghp_0123456789abcdef")?.contains("github_pat_") == true)
        #expect(await cloud.connect(.github, key: "github_pat_")?.contains("github_pat_") == true)
        #expect(await cloud.connect(.cursor, key: "crsr_01234:6789")?.contains("crsr_") == true)
        #expect(api.requests.isEmpty)
        #expect(store.read() == nil)
        #expect(cloud.problems.values.allSatisfy { !$0.contains("0123456789") })
        #expect(CloudKeyMaker.of("0123456789abcdef") == nil)
        #expect(CloudKeyMaker.of(key) == .cursor)
        #expect(CloudKeyMaker.of(token) == .github)
    }

    @Test func aPreviouslySavedKeyOfTheWrongFormatIsNeverSent() async {
        let api = FakeAPI(), saved = defaults(), tools = CloudAgentsTests.FakeTools()
        saved.set(["github"], forKey: "cloudAgents.services")
        saved.set(["github"], forKey: "cloudAgents.keyed")
        let store = DevinCloudTests.MemoryStore("unknown_0123456789abcdef")
        let cloud = cloud(api, defaults: saved, store: store, tools: tools)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        cloud.follow(agents: agents)
        await cloud.settle()
        #expect(cloud.problems[.github]?.contains("github_pat_") == true)
        #expect(api.requests.isEmpty)
        #expect(tools.runs.isEmpty)
    }

    // MARK: Runs left for later

    @Test func aRunLeftForLaterIsAskedForOnTheNextCheck() async {
        let api = FakeAPI()
        let items = (1...9).map { #"{"id": "bc-\#($0)", "status": "IDLE", "updatedAt": "\#(stamp())", "latestRunId": "run-\#($0)"}"# }
        api.answer("/v1/agents", #"{"items": [\#(items.joined(separator: ","))]}"#)
        // The first eight don't answer; only the ninth would.
        api.answer("/v1/agents/bc-9/runs/run-9", #"{"status": "FINISHED"}"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(api)
        cloud.follow(agents: agents)
        #expect(await cloud.connect(.cursor, key: key) == nil)
        await cloud.settle()
        #expect(!api.paths.contains("/v1/agents/bc-9/runs/run-9"))
        #expect(agents.thread("cursor-cloud:bc-9") == nil)
        // Nothing works or waits, but it's looked at again for the runs that weren't read.
        #expect(cloud.hasScheduledCheck)

        cloud.check()
        await cloud.settle()
        #expect(agents.thread("cursor-cloud:bc-9")?.status == .done)
        #expect(cloud.hasScheduledCheck)
    }

    // MARK: What's kept

    @Test func whatNoRowShowsAnyMoreIsForgotten() async {
        let tools = CloudAgentsTests.FakeTools()
        tools.answer("gh agent-task list", #"[{"id": "s1", "name": "Fix it", "state": "completed", "updatedAt": "\#(Date().ISO8601Format())", "pullRequestNumber": 7, "pullRequestUrl": "https://github.com/me/app/pull/7"}]"#)
        tools.answer("gh pr checks", #"[{"bucket": "pass"}]"#)
        let agents = AgentsCenter(settings: AgentsSettings(defaults: defaults()))
        let cloud = cloud(FakeAPI(), tools: tools)
        cloud.follow(agents: agents)
        #expect(await cloud.turnOn(.github) == nil)
        await cloud.settle()
        #expect(cloud.remembered == 2)

        // The list drops the finished row after a while, and GitHub no longer lists the task.
        agents.forget("github-cloud:s1")
        tools.answer("gh agent-task list", "[]")
        cloud.check()
        await cloud.settle()
        #expect(cloud.remembered == 0)
    }

    // MARK: Where a click goes

    @Test func onlyExpectedSitesOpenFromARow() {
        func opens(_ text: String, _ sites: [String] = CloudLinks.repositories) -> Bool { CloudLinks.web(text, on: sites) != nil }
        #expect(opens("https://github.com/me/app/pull/7"))
        #expect(opens("HTTPS://GitHub.com/me/app/pull/7"))
        #expect(opens("https://gitlab.com/me/app/-/merge_requests/7"))
        #expect(opens("https://app.devin.ai/sessions/x", CloudLinks.devin))
        #expect(!opens("http://github.com/me/app/pull/7"))
        #expect(!opens("https://evil.example/me/app/pull/7"))
        #expect(!opens("https://github.com.evil.example/me/app/pull/7"))
        #expect(!opens("https://evilgithub.com/me/app/pull/7"))
        #expect(!opens("https://github.com@evil.example/me/app/pull/7"))
        #expect(!opens("https://evil.example/github.com"))
        #expect(!opens("file:///etc/passwd"))
        #expect(!opens("https://github.com/me/app/pull/7", CloudLinks.cursor))
        // Grok Build (once Cursor): both of its sites open, and the keys are made on the new one.
        #expect(opens("https://grok.com/dashboard/cloud-agents", CloudLinks.cursor))
        #expect(opens("https://cursor.com/agents/bc-1", CloudLinks.cursor))
        #expect(!opens("https://grok.com.evil.example/agents", CloudLinks.cursor))
        #expect(CloudService.cursor.keyPage?.absoluteString == "https://grok.com/dashboard/api-keys")
    }

    // MARK: Redirects, on a real URLSession

    @Test(.serialized, arguments: ["https://api.cursor.com/v1/elsewhere", "https://evil.example/collect", "http://api.cursor.com/v1/agents"])
    func aRedirectIsNeverFollowed(to target: String) async throws {
        let configuration = DevinCloudAPI.configuration
        configuration.protocolClasses = [Redirecting.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: CloudAccountAPI.cursor.appending(path: "agents"))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        // The way every request is sent: the redirect is the answer, and nothing is asked of its target.
        Redirecting.redirect(to: URL(string: target)!)
        let (_, response) = try await DevinCloudAPI.send(request, on: session)
        #expect((response as? HTTPURLResponse)?.statusCode == 302)
        #expect(Redirecting.seen == [request.url!])

        // The same session without that guard does follow it, so the check above means something.
        Redirecting.redirect(to: URL(string: target)!)
        _ = try await session.data(for: request)
        #expect(Redirecting.seen == [request.url!, URL(string: target)!])
    }
}
