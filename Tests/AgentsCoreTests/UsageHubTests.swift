import Foundation
import Testing
@testable import AgentsCore

struct UsageHubTests {
    @Test(arguments: [
        "http://server.example:8317", "https://user:pass@server.example", "file:///tmp/quota.json",
        "https://example.test/quota?token=secret", "https://example.test/quota#part", "http://localhost.example",
    ])
    func rejectsUnsafeAddresses(_ address: String) {
        #expect(UsageHub.endpoint(address, kind: .http) == nil)
    }

    @Test func allowsHTTPSAndLoopbackAndNormalizesManagementPanel() throws {
        #expect(UsageHub.endpoint("http://localhost:8317", kind: .cliProxyAPI) != nil)
        #expect(UsageHub.endpoint("http://127.0.0.1:8317", kind: .http) != nil)
        #expect(UsageHub.endpoint("http://[::1]:8317", kind: .http) != nil)
        let endpoint = try #require(UsageHub.endpoint("HTTPS://Hub.Example:8443/proxy/management.html/", kind: .cliProxyAPI))
        #expect(endpoint.absoluteString == "https://hub.example:8443/proxy")
    }

    @Test func cliProxySeparatesLinkedAccountsAndKeepsUnavailableOnes() async throws {
        let hub = try hub(.cliProxyAPI, "https://hub.example/proxy")
        let api = UsageHubAPI { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key")
            #expect(request.url?.host == "hub.example")
            if request.httpMethod == "GET" {
                #expect(request.url?.path == "/proxy/v0/management/auth-files")
                return try response(request, """
                    {"files":[
                      {"id":"work","name":"work.json","auth_index":"a","provider":"codex","label":"Work","email":"work@example.test","success":12,"failed":1,"id_token":{"chatgpt_account_id":"fixture-workspace"}},
                      {"id":"personal","auth_index":"b","provider":"codex","email":"personal@example.test"},
                      {"id":"claude","auth_index":"c","provider":"claude","label":"Research"},
                      {"id":"missing","auth_index":"d","provider":"xai"},
                      {"id":"grok","auth_index":"e","provider":"xai"},
                      {"id":"disabled","auth_index":"f","provider":"claude","disabled":true},
                      {"id":"unknown","auth_index":"g","provider":"gemini","success":2,"failed":0},
                      {"id":"api","auth_index":"h","provider":"codex","account_type":"api_key"},
                      {"name":"disk-only.json","type":"gemini"},
                      {"id":"work","name":"work.json","auth_index":"duplicate","provider":"codex"}
                    ]}
                    """)
            }
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/proxy/v0/management/api-call")
            let data = try #require(request.httpBody)
            let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let header = try #require(body["header"] as? [String: String])
            #expect(body["method"] as? String == "GET")
            #expect(header["Authorization"] == "Bearer $TOKEN$")
            switch body["auth_index"] as? String {
            case "a":
                #expect(body["url"] as? String == "https://chatgpt.com/backend-api/wham/usage")
                #expect(header["ChatGPT-Account-Id"] == "fixture-workspace")
                return try proxyResponse(request, """
                    {"rate_limit":{"primary_window":{"used_percent":32,"limit_window_seconds":18000,"reset_at":1800000000},
                                   "secondary_window":{"used_percent":71,"limit_window_seconds":604800}}}
                    """)
            case "b":
                #expect(header["ChatGPT-Account-Id"] == nil)
                return try proxyResponse(request, """
                    {"rate_limit":{"primary_window":{"used_percent":90,"limit_window_seconds":604800},"secondary_window":null}}
                    """)
            case "c":
                #expect(body["url"] as? String == "https://api.anthropic.com/api/oauth/usage")
                return try proxyResponse(request, """
                    {"five_hour":{"utilization":42,"resets_at":"2027-01-02T04:05:06.123Z"},
                     "seven_day":{"utilization":null,"resets_at":null}}
                    """)
            case "d":
                return try proxyResponse(request, "provider rejected the read", status: 403)
            case "e":
                #expect(body["url"] as? String == "https://cli-chat-proxy.grok.com/v1/billing?format=credits")
                return try proxyResponse(request, """
                    {"config":{"creditUsagePercent":23,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","end":"2027-01-30T00:00:00Z"}}}
                    """)
            default:
                Issue.record("Requested quotas for an account that should only be listed or skipped.")
                throw UsageHubError.invalidResponse
            }
        }

        let accounts = try await api.accounts(hub: hub, token: "fixture-key")
        #expect(accounts.map(\.id) == ["work.json", "personal", "claude", "missing", "grok", "disabled", "unknown", "disk-only.json"])
        try #require(accounts.count == 8)
        #expect(accounts[0].windows.map(\.usedPercent) == [32, 71])
        #expect(accounts[0].windows.first?.resetsAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(accounts[0].email == "work@example.test")
        #expect(accounts[0].successfulRequests == 12)
        #expect(accounts[0].failedRequests == 1)
        #expect(accounts[1].windows.map(\.usedPercent) == [90])
        #expect(accounts[1].windows.first?.label == UsageLimit.Kind.weekly.label)
        #expect(accounts[2].windows.map(\.usedPercent) == [42])
        #expect(accounts[2].windows.first?.resetsAt != nil)
        #expect(accounts[3].windows.isEmpty)
        #expect(accounts[4].windows.map(\.usedPercent) == [23])
        #expect(accounts[5].isDisabled)
        #expect(accounts[6].successfulRequests == 2)
        #expect(accounts[7].provider == "gemini")
    }

    @Test func disconnectsCLIProxyAccountThroughManagementAPI() async throws {
        let hub = try hub(.cliProxyAPI, "https://hub.example/proxy")
        let api = UsageHubAPI { request in
            #expect(request.httpMethod == "DELETE")
            #expect(request.url?.absoluteString == "https://hub.example/proxy/v0/management/auth-files?name=work.json")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key")
            return try response(request, #"{"status":"ok"}"#)
        }
        try await api.disconnectAccount("work.json", hub: hub, token: "fixture-key")
    }

    @Test func readsVendorNeutralQuotaWindows() async throws {
        let hub = try hub(.http, "https://stats.example/quota")
        let api = UsageHubAPI { request in
            #expect(request.httpMethod == "GET")
            #expect(request.url?.path == "/quota")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return try response(request, """
                {"version":1,"accounts":[
                  {"id":"work","label":"Work","providerInstanceId":"ignored","provider":"Example","windows":[
                    {"id":"monthly","kind":"monthly","label":"Monthly budget","usedPercent":35,"resetsAt":"2027-01-01T00:00:00Z"},
                    {"id":"invalid","label":"Invalid","usedPercent":-1},
                    {"id":"over","label":"Over budget","usedPercent":115},
                    {"id":"monthly","label":"Duplicate","usedPercent":67}
                  ]},
                  {"id":"no-quota","label":"Linked account","windows":[]}
                ]}
                """)
        }
        let accounts = try await api.accounts(hub: hub, token: nil)
        #expect(accounts.map(\.label) == ["Work", "Linked account"])
        try #require(accounts.count == 2)
        #expect(accounts[0].provider == "Example")
        #expect(accounts[0].windows.map(\.id) == ["monthly", "over"])
        #expect(accounts[0].windows.map(\.usedPercent) == [35, 100])
        #expect(accounts[0].windows.first?.resetsAt != nil)
        #expect(accounts[1].windows.isEmpty)
    }

    @Test func rejectsUnknownVersionsAndResponsesFromAnotherAddress() async throws {
        let hub = try hub(.http, "https://stats.example/quota")
        let unsupported = UsageHubAPI { request in
            try response(request, #"{"version":2,"accounts":[]}"#)
        }
        await #expect(throws: UsageHubError.invalidResponse) { try await unsupported.accounts(hub: hub, token: nil) }

        let redirected = UsageHubAPI { request in
            try response(URLRequest(url: #require(URL(string: "https://other.example"))), #"{"version":1,"accounts":[]}"#)
        }
        await #expect(throws: UsageHubError.unavailable) { try await redirected.accounts(hub: hub, token: "fixture-key") }

        let rejected = UsageHubAPI { request in try response(request, "", status: 401) }
        await #expect(throws: UsageHubError.rejected) { try await rejected.accounts(hub: hub, token: "fixture-key") }
    }

    @MainActor
    @Test func persistsMetadataKeepsLastReadingOnFailureAndRemovesKeyOnDisconnect() async throws {
        let suite = "UsageHubTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let tokens = TestHubToken()
        let feed = HubFeed()
        let deletions = HubDeletions()
        let center = UsageHubs(defaults: defaults, read: { _, token in
            #expect(token == "fixture-key")
            return try await feed.load()
        }, tokenStore: { _ in tokens }, deleteAccount: { _, accountID, token in
            await deletions.record(accountID, token: token)
        })

        #expect(center.connect(kind: .cliProxyAPI, address: "http://localhost:8317", name: "Work", token: "") != nil)
        #expect(center.connect(kind: .cliProxyAPI, address: "http://localhost:8317", name: "Work", token: " fixture-key ") == nil)
        #expect(center.connect(kind: .cliProxyAPI, address: "http://localhost:8317/management.html", name: "Duplicate",
                               token: "fixture-key") != nil)
        let hub = try #require(center.connections.first)
        #expect(try tokens.read() == "fixture-key")
        #expect(UsageHubs(defaults: defaults).connections == [hub])
        let metadata = try #require(defaults.data(forKey: "agents.usageHubs"))
        #expect(!String(decoding: metadata, as: UTF8.self).contains("fixture-key"))

        center.refreshAll()
        try await waitUntil { center.readings[hub.id]?.checkedAt != nil }
        #expect(center.readings[hub.id]?.accounts.map(\.id) == ["fixture"])
        #expect(await feed.calls == 1)

        tokens.isReadable = false
        center.refresh(hub)
        #expect(center.readings[hub.id]?.problem == UsageHubError.keychain.message)
        #expect(center.readings[hub.id]?.accounts.map(\.id) == ["fixture"])
        #expect(await feed.calls == 1)

        tokens.isReadable = true
        center.refresh(hub)
        try await waitUntil { center.readings[hub.id]?.problem != nil }
        #expect(await feed.calls == 2)
        #expect(center.readings[hub.id]?.accounts.map(\.id) == ["fixture"])
        #expect(center.readings[hub.id]?.isRefreshing == false)

        let account = try #require(center.readings[hub.id]?.accounts.first)
        #expect(await center.disconnect(account, from: hub) == nil)
        #expect(await deletions.names == ["fixture"])
        #expect(await deletions.tokens == ["fixture-key"])
        #expect(center.readings[hub.id]?.accounts.isEmpty == true)

        #expect(center.disconnect(hub) == nil)
        #expect(try tokens.read() == nil)
        #expect(center.readings[hub.id] == nil)
        #expect(UsageHubs(defaults: defaults).connections.isEmpty)
    }

    @MainActor private func waitUntil(_ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        // Generous: CI runs every suite at once and the main actor can wait seconds for a turn.
        let deadline = clock.now + .seconds(10)
        while !condition() && clock.now < deadline { try await clock.sleep(for: .milliseconds(5)) }
        try #require(condition())
    }

    private func hub(_ kind: UsageHub.Kind, _ address: String) throws -> UsageHub {
        UsageHub(id: UUID(), kind: kind, name: "Fixture", url: try #require(UsageHub.endpoint(address, kind: kind)), hasToken: false)
    }
}

private actor HubFeed {
    private(set) var calls = 0

    func load() throws -> [UsageHubAccount] {
        calls += 1
        if calls > 1 { throw UsageHubError.unavailable }
        return [UsageHubAccount(id: "fixture", label: "Fixture", email: nil, provider: "Codex")]
    }
}

private actor HubDeletions {
    private(set) var names: [String] = []
    private(set) var tokens: [String?] = []

    func record(_ name: String, token: String?) {
        names.append(name)
        tokens.append(token)
    }
}

private final class TestHubToken: UsageHubTokenStore {
    private var token: String?

    var isReadable = true

    func read() throws -> String? {
        guard isReadable else { throw UsageHubError.keychain }
        return token
    }

    func save(_ token: String) -> Bool {
        self.token = token
        return true
    }

    func delete() -> Bool {
        token = nil
        return true
    }
}

private func response(_ request: URLRequest, _ body: String, status: Int = 200) throws -> (Data, URLResponse) {
    let url = try #require(request.url)
    let http = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    return (Data(body.utf8), http)
}

private func proxyResponse(_ request: URLRequest, _ body: String, status: Int = 200) throws -> (Data, URLResponse) {
    let envelope = try JSONSerialization.data(withJSONObject: ["status_code": status, "body": body])
    return try response(request, String(decoding: envelope, as: UTF8.self))
}
