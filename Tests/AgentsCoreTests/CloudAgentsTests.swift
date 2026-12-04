import Foundation
import Testing
@testable import AgentsCore

/// Codex cloud, GitHub's coding agent, pull request checks and Devin's quick replies (issue #55).
@MainActor
struct CloudAgentsTests {
    /// Answers like the tools: the output given for a command, by its first two words; counts the runs.
    final class FakeTools: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [String: CloudCommand.Output] = [:]
        private var _runs: [[String]] = []
        var installed = true
        var runs: [[String]] { lock.withLock { _runs } }

        func answer(_ command: String, _ json: String, status: Int32 = 0) {
            lock.withLock { answers[command] = .init(status: status, data: Data(json.utf8)) }
        }

        var run: CloudCommand.Run {
            { [self] program, arguments in
                lock.withLock {
                    _runs.append([program.rawValue] + arguments)
                    guard installed else { return nil }
                    return answers[([program.rawValue] + arguments.prefix(2)).joined(separator: " ")] ?? .init(status: 1, data: Data())
                }
            }
        }
    }

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "CloudAgentsTests.\(UUID().uuidString)")! }
    private func settings() -> AgentsSettings { AgentsSettings(defaults: defaults()) }

    // MARK: Finding and running the tools

    @Test func theUsersShellFindsAToolOffTheUsualPaths() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CloudAgentsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func program(_ name: String, _ script: String) throws -> URL {
            let url = folder.appending(path: name)
            try "#!/bin/sh\n\(script)\n".write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url
        }
        let gh = try program("gh", "exit 0")
        // A shell whose profile prints things of its own before the answer.
        let shell = try program("shell", "echo 'Welcome back!'; echo '\(gh.path)'; echo")
        #expect(CloudCommand.askShell(for: "gh", home: folder, shell: shell.path)?.path == gh.path)
        // Not found, something that isn't a program, or another tool: nothing.
        #expect(CloudCommand.askShell(for: "gh", home: folder, shell: try program("none", "echo 'gh not found'; exit 1").path) == nil)
        #expect(CloudCommand.askShell(for: "gh", home: folder, shell: try program("wrong", "echo '\(folder.path)/missing/gh'; echo '\(shell.path)'").path) == nil)
        #expect(CloudCommand.askShell(for: "gh", home: folder, shell: folder.appending(path: "no-such-shell").path) == nil)
        // The real shell is asked the way Terminal would find it.
        let found = CloudCommand.askShell(for: "sh", home: FileManager.default.homeDirectoryForCurrentUser, shell: "/bin/zsh")
        #expect(found?.lastPathComponent == "sh")
        // Where gh is usually installed, MacPorts and Nix included.
        #expect(CloudCommand.ghFolders(home: folder).contains("/opt/local/bin"))
        #expect(CloudCommand.ghFolders(home: folder).contains(folder.appending(path: ".nix-profile/bin").path))
    }

    @Test func aToolsErrorsAreKeptApartFromItsAnswer() throws {
        let output = try #require(CloudCommand.launch(URL(fileURLWithPath: "/bin/sh"), ["-c", "echo answer; echo 'unknown command \"agent-task\" for \"gh\"' >&2; exit 1"], environment: [:]))
        #expect(output.status == 1)
        #expect(String(decoding: output.data, as: UTF8.self) == "answer\n")
        #expect(output.message.contains("unknown command"))
        // Why gh's list failed is said as it is: too old, a token sign-in, or signed out.
        #expect(CloudAgents.failed(.github, saying: output.message).contains("too old"))
        #expect(CloudAgents.failed(.github, saying: "this command requires an OAuth token. Re-authenticate with: gh auth login").contains("browser"))
        #expect(CloudAgents.failed(.github, saying: "") == CloudAgents.signedOut(.github))
        // What the real Codex CLI (0.173) prints, signed out or with an API key, and with a sign-in ChatGPT turns down.
        #expect(CloudAgents.failed(.codex, saying: "Not signed in. Please run 'codex login' to sign in with ChatGPT, then re-run 'codex cloud'.").contains("codex login"))
        #expect(CloudAgents.failed(.codex, saying: "Error: http error: list_tasks failed: GET https://chatgpt.com/backend-api/wham/tasks/list?limit=20&task_filter=current failed: 401 Unauthorized").contains("turned down"))
        #expect(CloudAgents.failed(.codex, saying: "error: unrecognized subcommand 'cloud'").contains("too old"))
        #expect(CloudAgents.failed(.codex, saying: "").contains("codex cloud list"))
    }

    // MARK: Reading the tools

    @Test func codexTasksMapToAgentStatuses() throws {
        let json = #"""
        {"tasks": [
          {"id": "task_a", "url": "https://chatgpt.com/codex/tasks/task_a", "title": "Add CSV export", "status": "pending", "updated_at": "2026-11-21T10:00:00Z", "environment_label": "web"},
          {"id": "task_b", "url": "https://chatgpt.com/codex/tasks/task_b", "title": "Fix login", "status": "ready", "updated_at": "2026-11-21T10:00:00.123Z", "summary": {"files_changed": 3}},
          {"id": "task_c", "title": "Bump deps", "status": "error"},
          {"id": "task_d", "status": "applied", "url": "http://insecure.example"},
          {"id": "task_e", "status": "something-new"},
          {"status": "pending"}
        ], "cursor": null}
        """#
        let tasks = try #require(CloudService.codex.tasks(from: Data(json.utf8)))
        #expect(tasks.map(\.id) == ["task_a", "task_b", "task_c", "task_d"])
        #expect(tasks.map(\.status) == [.working, .done, .failed, .done])
        #expect(tasks[0].byline == "web")
        #expect(tasks[0].link?.absoluteString == "https://chatgpt.com/codex/tasks/task_a")
        #expect(tasks[1].byline == "3 files changed")
        #expect(tasks[1].changed != nil)
        #expect(tasks[3].link == nil)
        #expect(tasks[3].title == "Codex cloud")
        #expect(CloudService.codex.tasks(from: Data("not json".utf8)) == nil)
    }

    @Test func gitHubTasksKeepTheNewestPerPullRequestAndLinkIt() throws {
        let json = #"""
        [
          {"id": "s1", "name": "Fix the flaky test", "state": "completed", "repository": "me/app", "updatedAt": "2026-11-21T09:00:00Z",
           "pullRequestNumber": 7, "pullRequestUrl": "https://github.com/me/app/pull/7", "pullRequestState": "OPEN"},
          {"id": "s0", "name": "Fix the flaky test", "state": "failed", "repository": "me/app", "updatedAt": "2026-11-21T08:00:00Z",
           "pullRequestNumber": 7, "pullRequestUrl": "https://github.com/me/app/pull/7"},
          {"id": "s2", "name": "Add a dark mode", "state": "waiting_for_user", "repository": "me/app", "updatedAt": "2026-11-21T09:30:00Z",
           "pullRequestNumber": 8, "pullRequestUrl": "https://github.com/me/app/pull/8"},
          {"id": "s3", "name": "Speed up CI", "state": "timed_out", "updatedAt": "2026-11-21T07:00:00Z"},
          {"id": "s4", "state": "queued"}
        ]
        """#
        let tasks = try #require(CloudService.github.tasks(from: Data(json.utf8)))
        #expect(tasks.map(\.id) == ["s2", "s1", "s3", "s4"])
        #expect(tasks.map(\.status) == [.needsYou(.input), .done, .failed, .working])
        #expect(tasks[0].reason == "Waiting for you")
        #expect(tasks[0].link?.absoluteString == "https://github.com/me/app/pull/8/agent-sessions/s2")
        #expect(tasks[1].link?.absoluteString == "https://github.com/me/app/pull/7")
        #expect(tasks[1].byline == "app · PR #7 · Open")
        #expect(tasks[2].byline == "Timed out")
        #expect(tasks[3].title == "GitHub Copilot")
    }

    @Test func checksReadFromTheirBuckets() {
        func checks(_ buckets: String...) -> PullRequestChecks? {
            PullRequestChecks.from(Data(("[" + buckets.map { #"{"bucket": "\#($0)"}"# }.joined(separator: ",") + "]").utf8))
        }
        #expect(checks("pass", "skipping") == .passed)
        #expect(checks("pass", "pending") == .running)
        #expect(checks("pending", "fail") == .failed)
        #expect(checks("cancel") == .failed)
        #expect(checks() == nil)
        #expect(PullRequestChecks.from(Data("no checks reported".utf8)) == nil)
    }

    // MARK: Turning on

    @Test func turnOnSaysWhatsMissingAndStaysOff() async {
        let tools = FakeTools()
        tools.installed = false
        let store = defaults()
        let cloud = CloudAgents(defaults: store, run: tools.run)
        #expect(await cloud.turnOn(.github) == CloudAgents.missing(.github))
        #expect(cloud.state(.github) == .off)
        tools.installed = true
        #expect(await cloud.turnOn(.codex) == CloudAgents.failed(.codex, saying: ""))
        #expect(cloud.state(.codex) == .off)
        #expect(CloudAgents(defaults: store, run: tools.run).state(.codex) == .off)
    }

    @Test func nothingRunsUntilTurnedOnAndTasksShowAfter() async {
        let tools = FakeTools()
        tools.answer("codex cloud list", #"{"tasks": [{"id": "t1", "title": "Add CSV export", "status": "pending", "url": "https://chatgpt.com/codex/tasks/t1"}]}"#)
        let store = defaults()
        let agents = AgentsCenter(settings: settings())
        let cloud = CloudAgents(defaults: store, run: tools.run)
        cloud.follow(agents: agents)
        await cloud.settle()
        #expect(tools.runs.isEmpty)

        #expect(await cloud.turnOn(.codex) == nil)
        await cloud.settle()
        let thread = agents.thread("codex-cloud:t1")
        #expect(thread?.status == .working)
        #expect(thread?.isCloud == true)
        #expect(thread?.tool == .codex)
        #expect(thread?.project == "Codex cloud")
        #expect(cloud.hasScheduledCheck)
        #expect(!agents.isBusy)
        #expect(CloudAgents(defaults: store, run: tools.run).state(.codex) == .on)

        // Gone from the list while it worked: over.
        tools.answer("codex cloud list", #"{"tasks": []}"#)
        cloud.check()
        await cloud.settle()
        #expect(agents.thread("codex-cloud:t1")?.status == .stopped)

        cloud.turnOff(.codex)
        #expect(agents.thread("codex-cloud:t1") == nil)
        #expect(!cloud.hasScheduledCheck)
    }

    @Test func signingOutDropsTheRowsAndKeepsTrying() async {
        let tools = FakeTools()
        tools.answer("gh agent-task list", #"[{"id": "s1", "name": "Add a dark mode", "state": "waiting_for_user", "repository": "me/app"}, {"id": "s2", "name": "Speed up CI", "state": "in_progress"}]"#)
        let agents = AgentsCenter(settings: settings())
        let cloud = CloudAgents(defaults: defaults(), run: tools.run)
        cloud.follow(agents: agents)
        #expect(await cloud.turnOn(.github) == nil)
        await cloud.settle()
        #expect(agents.thread("github-cloud:s1")?.status == .needsYou(.input))
        #expect(agents.thread("github-cloud:s2")?.status == .working)

        // `gh auth logout`: nothing in the list can be trusted, and it's tried again later.
        tools.answer("gh agent-task list", "", status: 4)
        cloud.check()
        await cloud.settle()
        #expect(cloud.state(.github) == .unavailable)
        #expect(cloud.problems[.github] == CloudAgents.signedOut(.github))
        #expect(agents.thread("github-cloud:s1") == nil)
        #expect(agents.thread("github-cloud:s2") == nil)
        #expect(!agents.threads.contains { $0.status.needsYou })
        #expect(cloud.hasScheduledCheck)

        // The tool goes missing too: same.
        tools.installed = false
        cloud.check()
        await cloud.settle()
        #expect(cloud.problems[.github] == CloudAgents.missing(.github))
        #expect(cloud.hasScheduledCheck)

        // Signed in again: back without a click.
        tools.installed = true
        tools.answer("gh agent-task list", #"[{"id": "s2", "name": "Speed up CI", "state": "in_progress"}]"#)
        cloud.check()
        await cloud.settle()
        #expect(cloud.state(.github) == .on)
        #expect(cloud.problems[.github] == nil)
        #expect(agents.thread("github-cloud:s2")?.status == .working)
    }

    @Test func finishedPullRequestsGetTheirChecks() async {
        let tools = FakeTools()
        tools.answer("gh agent-task list", #"[{"id": "s1", "name": "Fix it", "state": "completed", "updatedAt": "\#(Date().ISO8601Format())", "pullRequestNumber": 7, "pullRequestUrl": "https://github.com/me/app/pull/7"}]"#)
        tools.answer("gh pr checks", #"[{"bucket": "pass"}, {"bucket": "pending"}]"#, status: 8)
        let agents = AgentsCenter(settings: settings())
        let cloud = CloudAgents(defaults: defaults(), run: tools.run)
        cloud.follow(agents: agents)
        #expect(await cloud.turnOn(.github) == nil)
        await cloud.settle()
        let thread = agents.thread("github-cloud:s1")
        #expect(thread?.status == .done)
        #expect(thread?.tool == .github)
        #expect(thread?.pullRequest?.absoluteString == "https://github.com/me/app/pull/7")
        #expect(thread?.checks == .running)
        #expect(cloud.hasScheduledCheck)
        #expect(tools.runs.contains(["gh", "pr", "checks", "https://github.com/me/app/pull/7", "--json", "bucket"]))

        tools.answer("gh pr checks", #"[{"bucket": "pass"}, {"bucket": "fail"}]"#, status: 1)
        cloud.check()
        await cloud.settle()
        #expect(agents.thread("github-cloud:s1")?.checks == .failed)
        #expect(!cloud.hasScheduledCheck)
    }

    // MARK: Devin quick replies

    @Test func devinStopSleepsARunningSessionAndArchiveTakesAFinishedOneAway() async throws {
        let fake = DevinCloudTests.FakeDevin()
        let now = Int(Date().timeIntervalSince1970)
        func session(_ id: String, _ detail: String, status: String = "running") -> String {
            #"{"session_id": "\#(id)", "status": "\#(status)", "status_detail": "\#(detail)", "url": "https://app.devin.ai/sessions/\#(id)", "created_at": \#(now), "updated_at": \#(now), "user_id": "me"}"#
        }
        let finished = session("devin-d", "waiting_for_user")
        let stopped = session("devin-r", "user_request", status: "suspended")
        fake.sessions = #"{"items": [\#(session("devin-r", "working")), \#(finished)], "has_next_page": false}"#
        let cloud = DevinCloud(defaults: defaults(), store: DevinCloudTests.MemoryStore(), send: fake.send)
        let agents = AgentsCenter(settings: settings())
        cloud.follow(agents: agents, usage: nil)
        #expect(await cloud.connect(token: "cog_secret123") == nil)
        await cloud.settle()
        let running = try #require(agents.thread("devin-cloud:devin-r"))
        let done = try #require(agents.thread("devin-cloud:devin-d"))
        #expect(running.quickReplies == [.stop])
        #expect(done.quickReplies == [.archive])

        let stopPath = "/v3/organizations/org-1/sessions/devin-r/sleep"
        let archivePath = "/v3/organizations/org-1/sessions/devin-d/archive"
        fake.actionStatus = 403
        fake.hold()
        agents.quickReply(.archive, to: running)
        agents.quickReply(.stop, to: running)
        agents.quickReply(.stop, to: running)
        await fake.arrived()
        #expect(agents.thread("devin-cloud:devin-r")?.status == .working)
        #expect(agents.thread("devin-cloud:devin-r")?.quickReplies == [])
        fake.release()
        await cloud.settle()
        #expect(fake.requests.filter { $0.httpMethod == "POST" }.compactMap { $0.url?.path() } == [stopPath])
        #expect(agents.thread("devin-cloud:devin-r")?.status == .working)
        #expect(agents.thread("devin-cloud:devin-r")?.quickReplies == [.stop])
        cloud.check()
        await cloud.settle()
        #expect(cloud.problem != nil)

        fake.actionStatus = 200
        fake.sessions = #"{"items": [\#(stopped), \#(finished)], "has_next_page": false}"#
        agents.quickReply(.stop, to: running)
        await cloud.settle()
        #expect(cloud.problem == nil)
        #expect(agents.thread("devin-cloud:devin-r")?.status == .stopped)
        #expect(agents.thread("devin-cloud:devin-r")?.quickReplies == [.archive])

        fake.hold()
        agents.quickReply(.archive, to: done)
        await fake.arrived()
        #expect(agents.thread("devin-cloud:devin-d")?.status == .done)
        #expect(agents.thread("devin-cloud:devin-d")?.quickReplies == [])
        fake.sessions = #"{"items": [\#(stopped)], "has_next_page": false}"#
        fake.release()
        await cloud.settle()
        #expect(agents.thread("devin-cloud:devin-d") == nil)
        #expect(fake.requests.filter { $0.httpMethod == "POST" }.compactMap { $0.url?.path() } == [stopPath, stopPath, archivePath])

        fake.sessions = #"{"items": [\#(stopped), \#(finished)], "has_next_page": false}"#
        cloud.check()
        await cloud.settle()
        #expect(agents.thread("devin-cloud:devin-d")?.quickReplies == [.archive])
    }

    @Test func practiceCloudListShowsEveryService() {
        let threads = PracticeAgents.cloudThreads(now: .now)
        let tools = Set(threads.map(\.tool))
        #expect(tools == [.devin, .codex, .github])
        #expect(threads.allSatisfy { $0.isCloud })
        #expect(threads.contains { !$0.quickReplies.isEmpty })
        #expect(threads.contains { $0.checks == .failed })
    }

    @Test func practiceLessonHasCloudAgentsThatAnswerQuickReplies() async throws {
        let center = AgentsCenter.practice()
        let ids = Set(center.threads.map(\.id))
        #expect(ids.isSuperset(of: [PracticeAgents.cloudAskingID, PracticeAgents.codexCloudID,
                                    PracticeAgents.copilotID, PracticeAgents.cloudID]))
        let asking = try #require(center.thread(PracticeAgents.cloudAskingID))
        center.quickReply(.stop, to: asking)
        #expect(center.thread(PracticeAgents.cloudAskingID)?.status == .stopped)
        #expect(center.thread(PracticeAgents.cloudAskingID)?.quickReplies == [])
    }
}
