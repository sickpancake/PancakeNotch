import AgentsCore
import Foundation
@testable import GitHubCore
@testable import ModuleGitHub
import NotchCore
import os
import SwiftUI
import Testing

struct GitHubGraphQLTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func decodesDedupesAndOrdersTheWork() throws {
        let payload = try GitHubGraphQL.payload(from: data(
            reviewRequested: [pull(id: "review", number: 20, title: "Review me", state: "OPEN", check: "SUCCESS")],
            authored: [
                pull(id: "review", number: 20, title: "Review me", state: "OPEN", check: "SUCCESS"),
                pull(id: "failing", number: 21, title: "Checks failed", state: "OPEN", check: "FAILURE", updatedAt: "2027-01-15T09:00:00Z"),
                pull(id: "draft", number: 22, title: "Draft", state: "OPEN", draft: true, check: "PENDING", updatedAt: "2027-01-15T10:00:00Z"),
            ],
            merged: [
                pull(id: "merged", number: 19, title: "Recently merged", state: "MERGED", review: "APPROVED", check: "SUCCESS", updatedAt: "2027-01-15T08:00:00Z"),
                pull(id: "old-merged", number: 18, title: "Old merge", state: "MERGED", review: "APPROVED", check: "SUCCESS", updatedAt: "2027-01-13T08:00:00Z"),
            ],
            assigned: [issue(id: "both", number: 9, title: "Assigned and mentioned")],
            mentioned: [issue(id: "both", number: 9, title: "Assigned and mentioned"), issue(id: "mention", number: 10, title: "Mentioned only")]
        ), now: now)

        #expect(payload.login == "you")
        #expect(payload.pullRequests.map(\.id) == ["review", "failing", "draft", "merged"])
        #expect(payload.pullRequests.first?.needsReview == true)
        #expect(payload.pullRequests.first?.checks == .passed)
        #expect(payload.pullRequests[1].checks == .failed)
        #expect(payload.pullRequests[2].isDraft)
        #expect(payload.pullRequests[3].state == .merged)
        #expect(!payload.pullRequests.contains { $0.id == "old-merged" })
        #expect(Set(payload.issues.map(\.id)) == ["both", "mention"])
        #expect(payload.issues.first { $0.id == "both" }?.reasons == [.assigned, .mentioned])
        #expect(payload.issues.first { $0.id == "both" }?.labels == ["enhancement", "module"])
    }

    @Test func invalidPayloadThrows() {
        #expect(throws: GitHubGraphQL.DecodeError.self) {
            try GitHubGraphQL.payload(from: Data("{}".utf8))
        }
    }

    private func data(reviewRequested: [String], authored: [String], merged: [String], assigned: [String], mentioned: [String]) -> Data {
        func search(_ nodes: [String]) -> String { #"{"nodes":[\#(nodes.joined(separator: ","))]}"# }
        return Data(#"""
        {"data":{"viewer":{"login":"you"},"reviewRequested":\#(search(reviewRequested)),"authored":\#(search(authored)),"merged":\#(search(merged)),"assigned":\#(search(assigned)),"mentioned":\#(search(mentioned))}}
        """#.utf8)
    }

    private func pull(id: String, number: Int, title: String, state: String, draft: Bool = false, review: String? = "REVIEW_REQUIRED",
                      check: String?, updatedAt: String = "2027-01-15T11:00:00Z") -> String {
        let reviewJSON = review.map { #""\#($0)""# } ?? "null"
        let checkJSON = check.map { #"{"state":"\#($0)"}"# } ?? "null"
        return #"""
        {"id":"\#(id)","number":\#(number),"title":"\#(title)","url":"https://github.com/acme/app/pull/\#(number)","updatedAt":"\#(updatedAt)","isDraft":\#(draft),"state":"\#(state)","reviewDecision":\#(reviewJSON),"author":{"login":"octocat"},"repository":{"nameWithOwner":"acme/app"},"commits":{"nodes":[{"commit":{"statusCheckRollup":\#(checkJSON)}}]}}
        """#
    }

    private func issue(id: String, number: Int, title: String) -> String {
        #"""
        {"id":"\#(id)","number":\#(number),"title":"\#(title)","url":"https://github.com/acme/app/issues/\#(number)","updatedAt":"2027-01-15T11:00:00Z","state":"OPEN","author":{"login":"octocat"},"repository":{"nameWithOwner":"acme/app"},"labels":{"nodes":[{"name":"enhancement"},{"name":"module"}]}}
        """#
    }
}

struct GitHubAttentionTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func pull(_ id: String, review: Bool = false, failing: Bool = false, merged: Bool = false, draft: Bool = false, age: TimeInterval = 60) -> GitHubPullRequest {
        GitHubPullRequest(id: id, number: 1, title: id, repo: "acme/app", author: "octocat",
                          url: URL(string: "https://github.com/acme/app/pull/1")!, isDraft: draft,
                          state: merged ? .merged : .open, review: .none, checks: failing ? .failed : .passed,
                          updatedAt: now - age, needsReview: review)
    }

    @Test func reviewsThenFailuresThenMerges() {
        #expect([GitHubPullRequest]().attention(now: now) == nil)
        #expect([pull("merge", merged: true)].attention(now: now)?.mark == .merged)
        #expect([pull("merge", merged: true), pull("fail", failing: true)].attention(now: now)?.mark == .failing)
        #expect([pull("merge", merged: true), pull("fail", failing: true), pull("review", review: true)].attention(now: now)?.mark == .review)
    }

    @Test func draftsAndOldMergesStayQuiet() {
        #expect([pull("draft", failing: true, draft: true)].attention(now: now) == nil)
        #expect([pull("old", merged: true, age: 25 * 3600)].attention(now: now) == nil)
    }
}

struct GitHubFilterTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func progressSeparatesActionWaitingAndDone() {
        #expect(pull("review", needsReview: true).progress == .review)
        #expect(pull("changes", review: .changesRequested).progress == .fix)
        #expect(pull("failing", checks: .failed).progress == .fix)
        #expect(pull("ready", review: .approved, checks: .passed).progress == .ready)
        #expect(pull("no-checks", review: .none, checks: .unknown).progress == .waiting)
        #expect(pull("review-required", review: .required, checks: .passed).progress == .waiting)
        #expect(pull("running", review: .approved, checks: .running).progress == .waiting)
        #expect(pull("draft", checks: .failed, isDraft: true).progress == .draft)
        #expect(pull("draft-review", isDraft: true, needsReview: true).progress == .review)
        #expect(pull("merged", state: .merged, needsReview: true).progress == .merged)
    }

    @Test func needsActionKeepsReviewsFixesAndReadyWork() {
        #expect(pull("review", needsReview: true).needsAction)
        #expect(pull("failing", checks: .failed).needsAction)
        #expect(pull("ready", review: .approved, checks: .passed).needsAction)
        #expect(!pull("waiting", review: .required, checks: .passed).needsAction)
        #expect(!pull("draft", isDraft: true).needsAction)
        #expect(!pull("merged", state: .merged).needsAction)
    }

    @MainActor
    @Test func filtersChooseVisiblePracticeWork() {
        let center = GitHubCenter.practice()
        #expect(center.visiblePullRequests.count == 5)
        #expect(center.visibleIssues.count == 2)

        center.settings.pullRequestFilter = .needsAction
        #expect(Set(center.visiblePullRequests.map(\.id)) == ["practice-review", "practice-failing", "practice-ready"])

        center.settings.pullRequestFilter = .open
        #expect(center.visiblePullRequests.contains { $0.id == "practice-draft" })
        #expect(!center.visiblePullRequests.contains { $0.id == "practice-merged" })

        center.settings.pullRequestFilter = .everything
        #expect(center.visiblePullRequests.count == 5)

        center.settings.issueFilter = .assigned
        #expect(center.visibleIssues.map(\.id) == ["practice-issue"])
        center.settings.issueFilter = .mentioned
        #expect(Set(center.visibleIssues.map(\.id)) == ["practice-issue", "practice-mentioned"])
        center.settings.issueFilter = .assignedAndMentioned
        #expect(center.visibleIssues.count == 2)

        let filteredOut = GitHubCenter.practiceFilteredOut()
        #expect(filteredOut.visiblePullRequests.isEmpty)
        #expect(filteredOut.visibleIssues.isEmpty)
        #expect(!filteredOut.pullRequests.isEmpty)
        #expect(!filteredOut.issues.isEmpty)
        #expect(GitHubText.summary(filteredOut) == "Nothing to show")
    }

    private func pull(_ id: String, review: GitHubReviewState = .none, checks: GitHubCheckState = .unknown,
                      isDraft: Bool = false, state: GitHubPullState = .open, needsReview: Bool = false) -> GitHubPullRequest {
        GitHubPullRequest(id: id, number: 1, title: id, repo: "acme/app", author: "octocat",
                          url: URL(string: "https://github.com/acme/app/pull/1")!, isDraft: isDraft,
                          state: state, review: review, checks: checks, updatedAt: now, needsReview: needsReview)
    }
}

@MainActor
struct GitHubSettingsTests {
    @Test func persistence() throws {
        let name = "GitHubSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = GitHubSettings(defaults: defaults)
        #expect(!settings.isEnabled)
        #expect(settings.showEarCount)
        #expect(settings.pullRequestFilter == .needsAction)
        #expect(settings.issueFilter == .assignedAndMentioned)
        settings.isEnabled = true
        settings.showEarCount = false
        settings.peekMerged = false
        settings.pullRequestFilter = .open
        settings.issueFilter = .assigned
        let reloaded = GitHubSettings(defaults: defaults)
        #expect(reloaded.isEnabled)
        #expect(!reloaded.showEarCount)
        #expect(!reloaded.peekMerged)
        #expect(reloaded.peekReviewRequested)
        #expect(reloaded.pullRequestFilter == .open)
        #expect(reloaded.issueFilter == .assigned)
    }
}

@MainActor
struct GitHubCenterTests {
    @Test func refreshUsesTheCLIAndAnnouncesNewReviewRequests() async throws {
        let payload = try payloadWithReview()
        let box = ResponseBox(output: CloudCommand.Output(status: 0, data: payload.empty))
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, arguments in box.next(arguments) })
        var alerts: [GitHubAlert] = []
        center.onAlert = { alerts.append($0) }

        await waitForRefresh(center)
        #expect(center.connection == .signedIn("you"))
        #expect(center.pullRequests.isEmpty)
        #expect(box.calls.count == 1)
        #expect(box.calls[0].prefix(2) == ["api", "graphql"])
        #expect(box.calls[0].joined(separator: " ").contains("review-requested:@me"))

        box.output = CloudCommand.Output(status: 0, data: payload.review)
        await waitForRefresh(center)
        #expect(center.pullRequests.map(\.id) == ["review"])
        #expect(alerts.map(\.kind) == [.reviewRequested])
    }

    @Test func manualRefreshWaitsUntilTheModuleIsEnabled() async throws {
        let payload = GitHubGraphQLTests().dataForCenter(review: false)
        let box = ResponseBox(output: CloudCommand.Output(status: 0, data: payload))
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        let center = GitHubCenter(settings: settings, run: { _, arguments in box.next(arguments) })
        #expect(!settings.isEnabled)
        center.refresh()
        try await Task.sleep(for: .milliseconds(50))
        #expect(box.callCount == 0)

        settings.isEnabled = true
        await waitForRefresh(center)
        #expect(center.connection == .signedIn("you"))
        #expect(box.callCount == 1)
    }

    @Test func authenticationFailureBecomesSignedOut() async throws {
        let payload = try payloadWithReview()
        let box = ResponseBox(output: CloudCommand.Output(status: 0, data: payload.review))
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, _ in box.next([]) })
        await waitForRefresh(center)
        #expect(!center.pullRequests.isEmpty)

        box.output = CloudCommand.Output(status: 1, data: Data(), message: "You are not logged into any GitHub hosts.")
        center.refresh()
        for _ in 0..<100 where center.connection != .signedOut { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(center.connection == .signedOut)
        #expect(center.pullRequests.isEmpty)
        #expect(center.issues.isEmpty)
        #expect(center.problem == nil)
    }

    @Test func practiceOpenRecordsOnlyGitHubHTTPSLinks() throws {
        let center = GitHubCenter.practice()
        center.open(try #require(URL(string: "https://github.com/acme/app/pull/1")))
        center.open(try #require(URL(string: "https://github.com.evil.example/acme/app/pull/1")))
        center.open(try #require(URL(string: "http://github.com/acme/app/pull/1")))
        #expect(center.openedURLs == [URL(string: "https://github.com/acme/app/pull/1")!])
    }

    @Test func signInFailureSurfacesTheCLIError() async throws {
        let fake = try fakeCLI("echo 'gh: authentication failed' >&2\nexit 1")
        defer { try? FileManager.default.removeItem(at: fake.folder) }
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        let center = GitHubCenter(settings: settings, run: { _, _ in nil }, loginBinary: fake.binary)

        center.connect()
        #expect(center.connection == .connecting)
        for _ in 0..<200 where center.connection != .signedOut { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(center.connection == .signedOut)
        #expect(center.problem == "gh: authentication failed")
    }

    @Test func cancellingSignInReturnsToConnect() async throws {
        let fake = try fakeCLI("sleep 30")
        defer { try? FileManager.default.removeItem(at: fake.folder) }
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        let center = GitHubCenter(settings: settings, run: { _, _ in nil }, loginBinary: fake.binary)

        center.connect()
        #expect(center.connection == .connecting)
        center.cancelConnect()
        #expect(center.connection == .signedOut)
        #expect(center.problem == nil)
    }

    @Test func aRefreshAlreadyInFlightDoesNotCancelDeviceSignIn() async throws {
        let fake = try fakeCLI("sleep 30")
        defer { try? FileManager.default.removeItem(at: fake.folder) }
        let gate = RefreshGate(output: CloudCommand.Output(status: 1, data: Data(), message: "You are not logged into any GitHub hosts."))
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, _ in await gate.next() }, loginBinary: fake.binary)

        center.refresh()
        for _ in 0..<100 where !gate.hasStarted { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(gate.hasStarted)
        #expect(center.isRefreshing)

        center.connect()
        #expect(center.connection == .connecting)
        gate.open()
        for _ in 0..<100 where center.isRefreshing { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(center.connection == .connecting)
        center.cancelConnect()
    }

    @Test func rerunFindsTheFailedWorkflowAndRerunsOnlyFailedJobs() async throws {
        let checks = Data(#"[{"bucket":"pass","link":"https://github.com/acme/app/actions/runs/111/job/1"},{"bucket":"fail","link":"https://github.com/acme/app/actions/runs/222/job/2"}]"#.utf8)
        let emptyPayload = GitHubGraphQLTests().dataForCenter(review: false)
        let box = ResponseBox(outputs: [
            CloudCommand.Output(status: 1, data: checks),
            CloudCommand.Output(status: 0, data: Data()),
            CloudCommand.Output(status: 0, data: emptyPayload),
        ])
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, arguments in box.next(arguments) })
        let request = GitHubPullRequest(id: "failing", number: 21, title: "Checks failed", repo: "acme/app", author: "you",
                                        url: try #require(URL(string: "https://github.com/acme/app/pull/21")), isDraft: false,
                                        state: .open, review: .required, checks: .failed, updatedAt: .now, needsReview: false)

        center.rerun(request)
        for _ in 0..<100 where box.callCount < 2 { try await Task.sleep(nanoseconds: 5_000_000) }

        #expect(box.call(at: 0) == ["pr", "checks", "21", "--repo", "acme/app", "--json", "bucket,link"])
        #expect(box.call(at: 1) == ["run", "rerun", "222", "--repo", "acme/app", "--failed"])
    }

    @Test(arguments: ["pr", "run"], [false, true])
    func disablingGitHubDuringRerunPreventsFurtherCommands(_ pausedCommand: String, reenable: Bool) async throws {
        let checks = Data(#"[{"bucket":"fail","link":"https://github.com/acme/app/actions/runs/222/job/2"}]"#.utf8)
        let lookup = CloudCommand.Output(status: 1, data: checks)
        let box = ResponseBox(output: lookup)
        let gate = RefreshGate(output: pausedCommand == "pr" ? lookup : CloudCommand.Output(status: 0, data: Data()))
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, arguments in
            if arguments.first == pausedCommand { return await gate.next() }
            return box.next(arguments)
        })
        let request = try #require(GitHubCenter.practice().pullRequests.first { $0.checks == .failed && !$0.needsReview })
        center.rerun(request)
        for _ in 0..<100 where !gate.hasStarted { try await Task.sleep(for: .milliseconds(5)) }
        #expect(gate.hasStarted)
        settings.isEnabled = false
        center.stop()
        settings.isEnabled = reenable
        gate.open()
        for _ in 0..<100 where !center.rerunning.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(center.rerunning.isEmpty)
        #expect(box.callCount == (pausedCommand == "pr" ? 0 : 1))
    }

    @Test func rerunFailureSurfacesTheCLIError() async throws {
        let checks = Data(#"[{"bucket":"fail","link":"https://github.com/acme/app/actions/runs/222/job/2"}]"#.utf8)
        let box = ResponseBox(outputs: [
            CloudCommand.Output(status: 1, data: checks),
            CloudCommand.Output(status: 1, data: Data(), message: "gh: the workflow cannot be rerun"),
        ])
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubCenterTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, arguments in box.next(arguments) })
        let request = GitHubPullRequest(id: "failing", number: 21, title: "Checks failed", repo: "acme/app", author: "you",
                                        url: try #require(URL(string: "https://github.com/acme/app/pull/21")), isDraft: false,
                                        state: .open, review: .required, checks: .failed, updatedAt: .now, needsReview: false)

        center.rerun(request)
        for _ in 0..<200 where center.rerunning.contains(request.id) { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(box.callCount == 2)
        #expect(center.problem == "gh: the workflow cannot be rerun")
    }

    @Test func failedRunIDReadsOnlyFailingActionsLinks() throws {
        let data = Data(#"[{"bucket":"pass","link":"https://github.com/acme/app/actions/runs/111/job/1"},{"bucket":"fail","link":"https://github.com/acme/app/actions/runs/222/job/2"}]"#.utf8)
        #expect(GitHubCenter.failedRunID(in: data) == "222")
        #expect(GitHubCenter.failedRunID(in: Data(#"[{"bucket":"fail","link":"https://ci.example/build/1"}]"#.utf8)) == nil)
    }

    @Test func practiceRerunRecordsTheClickWithoutOpeningAnything() {
        let center = GitHubCenter.practice()
        let request = center.pullRequests.first { $0.checks == .failed && !$0.needsReview }
        #expect(request != nil)
        if let request { center.rerun(request) }
        #expect(center.rerunRequests == [request?.id].compactMap { $0 })
        #expect(center.openedURLs.isEmpty)
    }

    @Test func reviewRequestsCannotBeRerun() throws {
        let center = GitHubCenter.practice()
        let request = GitHubPullRequest(id: "review", number: 20, title: "Review me", repo: "acme/app", author: "octocat",
                                        url: try #require(URL(string: "https://github.com/acme/app/pull/20")), isDraft: false,
                                        state: .open, review: .required, checks: .failed, updatedAt: .now, needsReview: true)
        center.rerun(request)
        #expect(center.rerunRequests.isEmpty)
    }

    private func waitForRefresh(_ center: GitHubCenter) async {
        let before = center.lastRefresh
        center.refresh()
        for _ in 0..<100 where center.lastRefresh == before {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func payloadWithReview() throws -> (empty: Data, review: Data) {
        let tests = GitHubGraphQLTests()
        let empty = tests.dataForCenter(review: false)
        let review = tests.dataForCenter(review: true)
        return (empty, review)
    }

    private func fakeCLI(_ body: String) throws -> (binary: URL, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GitHubFakeCLI-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let binary = folder.appending(path: "gh")
        try ("#!/bin/sh\n" + body + "\n").write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        return (binary, folder)
    }

    final class RefreshGate: @unchecked Sendable {
        private struct State {
            var started = false
            var opened = false
        }

        private let output: CloudCommand.Output
        private let state = OSAllocatedUnfairLock(initialState: State())

        init(output: CloudCommand.Output) {
            self.output = output
        }

        var hasStarted: Bool {
            state.withLock { $0.started }
        }

        func open() {
            state.withLock { $0.opened = true }
        }

        func next() async -> CloudCommand.Output {
            state.withLock { $0.started = true }
            while !state.withLock({ $0.opened }) {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            return output
        }
    }

    final class ResponseBox: @unchecked Sendable {
        private var outputs: [CloudCommand.Output]
        private(set) var calls: [[String]] = []
        private let lock = NSLock()

        var output: CloudCommand.Output {
            get { outputs[0] }
            set { outputs[0] = newValue }
        }

        convenience init(output: CloudCommand.Output) {
            self.init(outputs: [output])
        }

        init(outputs: [CloudCommand.Output]) {
            self.outputs = outputs
        }

        var callCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return calls.count
        }

        func call(at index: Int) -> [String]? {
            lock.lock()
            defer { lock.unlock() }
            return calls.indices.contains(index) ? calls[index] : nil
        }

        func next(_ arguments: [String]) -> CloudCommand.Output {
            lock.lock()
            defer { lock.unlock() }
            if !arguments.isEmpty { calls.append(arguments) }
            return outputs.count == 1 ? outputs[0] : outputs.removeFirst()
        }
    }
}

@MainActor
struct GitHubTextTests {
    @Test func pullRequestLinesIncludeReviewAndCheckStates() throws {
        func request(review: GitHubReviewState, checks: GitHubCheckState) -> GitHubPullRequest {
            GitHubPullRequest(id: "one", number: 1, title: "One", repo: "acme/app", author: "you",
                              url: URL(string: "https://github.com/acme/app/pull/1")!, isDraft: false,
                              state: .open, review: review, checks: checks, updatedAt: .now, needsReview: false)
        }
        #expect(GitHubText.pullRequestLine(request(review: .approved, checks: .passed)).contains("Approved · Checks passed"))
        #expect(GitHubText.pullRequestLine(request(review: .changesRequested, checks: .failed)).contains("Changes requested · Checks failed"))
        #expect(GitHubText.pullRequestLine(request(review: .none, checks: .running)).contains("Checks running"))
        #expect(GitHubText.pullRequestLine(request(review: .approved, checks: .passed)).hasPrefix("you · "))
    }
}

@MainActor
struct GitHubModuleTests {
    @Test func attentionDrivesTheEarAndFocus() {
        let module = GitHubModule.practice()
        #expect(module.isActive)
        #expect(module.waitsForYou)
        #expect(module.menuStatus?.contains("1 review") == true)
        #expect(module.earConfiguration != nil)

        let empty = GitHubModule(center: .practiceEmpty())
        #expect(!empty.isActive)
        #expect(!empty.waitsForYou)
        #expect(empty.isIdleForOpening)
    }

    @Test func reviewOpensTheFilesPageInPractice() throws {
        let module = GitHubModule.practice()
        let request = try #require(module.center.pullRequests.first)
        module.open(request, review: true)
        #expect(module.center.openedURLs.first?.absoluteString == request.url.absoluteString + "/files")
    }

    @Test func widgetsOnlyForGitHub() {
        let module = GitHubModule.practice()
        let context = HomeWidgetContext(size: CGSize(width: 180, height: 60), isLive: false, isSnapshot: true)
        #expect(module.homeWidget(.github, size: .small, context: context) != nil)
        #expect(module.homeWidget(.notes, size: .small, context: context) == nil)
        #expect(HomeWidgetKind.kinds(forModule: "github") == [.github])
    }

    @Test func openingTheNotchOnAnotherModuleRefreshesGitHub() async throws {
        let payload = GitHubGraphQLTests().dataForCenter(review: false)
        let box = GitHubCenterTests.ResponseBox(output: CloudCommand.Output(status: 0, data: payload))
        let settings = GitHubSettings(defaults: try #require(UserDefaults(suiteName: "GitHubModuleTests.\(UUID().uuidString)")))
        settings.isEnabled = true
        let center = GitHubCenter(settings: settings, run: { _, arguments in box.next(arguments) })
        let module = GitHubModule(center: center)
        let other = OtherModule()
        let notch = NotchViewModel(layout: NotchLayout(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982))),
                                   state: .compact, isMissionControlActive: { false })
        notch.modules = [other, module]
        #expect(box.callCount == 0)

        notch.open(focusing: "other")
        for _ in 0..<100 where box.callCount == 0 { try await Task.sleep(nanoseconds: 5_000_000) }
        #expect(box.callCount == 1)
        #expect(notch.selectedModule?.moduleID == "other")

        notch.close()
        notch.open(focusing: "other")
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(box.callCount == 1)
        notch.modules = []
    }

    @Test func simultaneousAlertsAreShownOneAtATime() async throws {
        let center = GitHubCenter.practiceEmpty()
        let module = GitHubModule(center: center)
        let notch = NotchViewModel(layout: NotchLayout(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982))),
                                   state: .compact, isMissionControlActive: { false })
        notch.modules = [module]
        func alert(_ number: Int) -> GitHubAlert {
            GitHubAlert(kind: .checksFailed, title: "Checks failed", repo: "acme/app", number: number,
                        url: URL(string: "https://github.com/acme/app/pull/\(number)")!)
        }

        center.onAlert?(alert(21))
        center.onAlert?(alert(22))
        #expect(module.peekAlert?.number == 21)
        #expect(module.peekSummary == "Checks failed has failing checks · acme/app #21")
        #expect(notch.peekModuleID == "github")

        notch.endPeek(of: module)
        for _ in 0..<200 where module.peekAlert?.number != 22 { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(module.peekAlert?.number == 22)
        notch.endPeek(of: module)
        notch.modules = []
    }
}

@MainActor
private final class OtherModule: NotchModule {
    let moduleID = "other"
    let title = "Other"
    func attach(to notch: NotchViewModel?) {}
    func expandedView(layout: NotchLayout) -> AnyView { AnyView(EmptyView()) }
}

private extension GitHubGraphQLTests {
    func dataForCenter(review: Bool) -> Data {
        let nodes = review ? [pullForCenter()] : []
        return Data(#"""
        {"data":{"viewer":{"login":"you"},"reviewRequested":{"nodes":[\#(nodes.joined())]},"authored":{"nodes":[]},"merged":{"nodes":[]},"assigned":{"nodes":[]},"mentioned":{"nodes":[]}}}
        """#.utf8)
    }

    func pullForCenter() -> String {
        #"""
        {"id":"review","number":20,"title":"Review me","url":"https://github.com/acme/app/pull/20","updatedAt":"2027-01-15T11:00:00Z","isDraft":false,"state":"OPEN","reviewDecision":"REVIEW_REQUIRED","author":{"login":"octocat"},"repository":{"nameWithOwner":"acme/app"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]}}
        """#
    }
}
