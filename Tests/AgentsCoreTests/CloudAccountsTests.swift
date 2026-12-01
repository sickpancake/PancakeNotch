import Foundation
import Testing
@testable import AgentsCore

/// Cursor's cloud agents and GitHub Copilot followed with a key of the user's (issue #55).
@MainActor
struct CloudAccountsTests {
    /// Answers like the services' APIs: the JSON given for a path; keeps the requests.
    final class FakeAPI: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [String: (status: Int, json: String)] = [:]
        private var _requests: [URLRequest] = []
        var isOffline = false
        var requests: [URLRequest] { lock.withLock { _requests } }
        var paths: [String] { requests.map { $0.url?.path() ?? "" } }

        func answer(_ path: String, _ json: String, status: Int = 200) {
            lock.withLock { answers[path] = (status, json) }
        }

        var send: DevinCloudAPI.Send {
            { [self] request in
                try lock.withLock {
                    _requests.append(request)
                    if isOffline { throw URLError(.notConnectedToInternet) }
                    let answer = answers[request.url?.path() ?? ""] ?? (404, "{}")
                    return (Data(answer.json.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
                }
            }
        }
    }

    private let key = "key_0123456789abcdef"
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
        #expect(found.tasks[2].title == "Cursor cloud agents")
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
        _ = try await CloudAccountAPI(service: .github, token: key, send: api.send).tasks()
        #expect(api.requests.map { $0.url?.scheme } == ["https", "https"])
        #expect(api.requests.map { $0.url?.host() } == ["api.cursor.com", "api.github.com"])
        #expect(api.requests.allSatisfy { ($0.httpMethod ?? "GET") == "GET" && $0.httpBody == nil })
        #expect(api.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer \(key)" })
        #expect(api.requests.allSatisfy { $0.url?.absoluteString.contains(key) == false })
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
        let found = try await CloudAccountAPI(service: .github, token: key, send: api.send).tasks()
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
        func failure() async -> DevinCloudAPI.Failure? {
            do { _ = try await CloudAccountAPI(service: .cursor, token: key, send: api.send).tasks(); return nil } catch { return error }
        }
        for (status, expected) in [(401, DevinCloudAPI.Failure.rejected), (403, .forbidden), (429, .slowDown), (500, .unavailable), (302, .unavailable)] {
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
        #expect(await cloud.connect(.github, key: key) == CloudAgents.turnedDown(.github, .forbidden))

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

        // Offline, a server error, too many requests: the row stays, and it's tried again later.
        for status in [0, 500, 429] {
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
        #expect(await cloud.connect(.github, key: key) == nil)
        await cloud.settle()
        #expect(agents.thread("github-cloud:t1")?.status == .working)
        // With a token the GitHub CLI isn't asked for the list.
        #expect(!tools.runs.contains { $0.prefix(2) == ["gh", "agent-task"] })

        api.answer("/agents/tasks", "{}", status: 401)
        cloud.check()
        await cloud.settle()
        #expect(cloud.state(.github) == .unavailable)
        #expect(cloud.problems[.github] == CloudAgents.turnedDown(.github, .rejected))
        #expect(agents.thread("github-cloud:t1") == nil)
        #expect(cloud.hasScheduledCheck)
        // The key stays in the Keychain until Disconnect.
        #expect(store.read() == key)
    }
}
