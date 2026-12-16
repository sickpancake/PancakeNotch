import Foundation

struct UsageHubAPI: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    var send: Send = Self.sendRequest

    private static let maximumResponseBytes = 2 * 1024 * 1024
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static func sendRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return (Data(), response)
        }
        guard response.expectedContentLength <= maximumResponseBytes else { throw UsageHubError.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumResponseBytes else { throw UsageHubError.invalidResponse }
            data.append(byte)
        }
        return (data, response)
    }

    func accounts(hub: UsageHub, token: String?) async throws -> [UsageHubAccount] {
        guard let url = UsageHub.endpoint(hub.url.absoluteString, kind: hub.kind) else { throw UsageHubError.invalidURL }
        if hub.kind == .http {
            let data = try await request(url, token: token)
            return try decodeHTTP(data)
        }
        guard let token, !token.isEmpty else { throw UsageHubError.missingToken }
        let management = url.appending(path: "v0/management")
        let inventory = try await request(management.appending(path: "auth-files"), token: token)
        let files = try Self.decode(AuthFiles.self, from: inventory).files
        var seen: Set<String> = []
        let accounts = files.filter { !$0.identifier.isEmpty && !$0.isAPIKey && seen.insert($0.identifier).inserted }
        // A slow provider should not make each account wait in line or cause a burst of requests.
        return try await withThrowingTaskGroup(of: (Int, UsageHubAccount).self) { group in
            var next = 0
            for _ in 0..<min(4, accounts.count) {
                let index = next
                group.addTask { (index, try await read(accounts[index], management: management, token: token)) }
                next += 1
            }
            var results: [(Int, UsageHubAccount)] = []
            while let result = try await group.next() {
                results.append(result)
                try Task.checkCancellation()
                if next < accounts.count {
                    let index = next
                    group.addTask { (index, try await read(accounts[index], management: management, token: token)) }
                    next += 1
                }
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Takes one linked account off a CLIProxyAPI hub. `accountID` is the auth file's name when the
    /// hub provides one, or its id on older hubs.
    func disconnectAccount(_ accountID: String, hub: UsageHub, token: String?) async throws {
        guard hub.kind == .cliProxyAPI, let token, !token.isEmpty else { throw UsageHubError.missingToken }
        let management = hub.url.appending(path: "v0/management/auth-files")
        guard var parts = URLComponents(url: management, resolvingAgainstBaseURL: false) else { throw UsageHubError.invalidURL }
        parts.queryItems = [URLQueryItem(name: "name", value: accountID)]
        guard let url = parts.url else { throw UsageHubError.invalidURL }
        _ = try await request(url, token: token, method: "DELETE")
    }

    private func request(_ url: URL, token: String?, body: ProxyCall? = nil, method: String = "GET") async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        } else {
            request.httpMethod = method
        }
        let (data, response) = try await send(request)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw UsageHubError.unavailable }
        if http.statusCode == 401 || http.statusCode == 403 { throw UsageHubError.rejected }
        guard (200..<300).contains(http.statusCode) else { throw UsageHubError.unavailable }
        guard data.count <= Self.maximumResponseBytes else { throw UsageHubError.invalidResponse }
        return data
    }

    private func read(_ file: AuthFile, management: URL, token: String) async throws -> UsageHubAccount {
        let provider = displayText(file.provider) ?? displayText(file.type) ?? ""
        let providerLabel: String?
        switch provider.lowercased() {
        case "codex": providerLabel = "Codex"
        case "claude": providerLabel = "Claude"
        case "xai", "grok": providerLabel = "Grok"
        default: providerLabel = displayText(provider)
        }
        let email = displayText(file.email)
        let label = displayText(file.label) ?? email ?? (file.identifier as NSString).lastPathComponent
        var account = UsageHubAccount(id: file.identifier, label: label, email: email, provider: providerLabel,
                                      successfulRequests: file.success, failedRequests: file.failed,
                                      isDisabled: file.disabled == true)
        guard !account.isDisabled, let index = file.auth_index, !index.isEmpty else { return account }

        var header = ["Authorization": "Bearer $TOKEN$"]
        let url: String
        // Keep OAuth tokens on the hub. Targets are fixed here, never taken from the hub response.
        switch provider.lowercased() {
        case "codex":
            url = "https://chatgpt.com/backend-api/wham/usage"
            header["OpenAI-Beta"] = "codex-1"
            header["ChatGPT-Account-Id"] = file.id_token?.chatgpt_account_id.flatMap {
                !$0.isEmpty && $0.utf8.allSatisfy { (33...126).contains($0) } ? $0 : nil
            }
        case "claude":
            url = "https://api.anthropic.com/api/oauth/usage"
            header["anthropic-beta"] = "oauth-2025-04-20"
            // This endpoint expects the Claude Code OAuth client headers.
            header["User-Agent"] = "claude-code/2.1.273"
        case "xai", "grok":
            url = "https://cli-chat-proxy.grok.com/v1/billing?format=credits"
            header["x-xai-token-auth"] = "xai-grok-cli"
            header["x-grok-client-version"] = "1.0.77"
        default:
            return account
        }
        do {
            let data = try await request(management.appending(path: "api-call"), token: token,
                                         body: ProxyCall(auth_index: index, url: url, header: header))
            let response = try Self.decode(ProxyResponse.self, from: data)
            if (200..<300).contains(response.status_code) {
                account.windows = try Self.windows(for: provider.lowercased(), in: Data(response.body.utf8))
            }
        } catch {
            try Task.checkCancellation()
            // A provider error leaves its linked account and the hub's request counts visible.
        }
        return account
    }

    private static func windows(for provider: String, in data: Data) throws -> [UsageHubWindow] {
        switch provider {
        case "codex":
            guard let limits = try decode(CodexUsage.self, from: data).rate_limit else { return [] }
            return [limits.primary_window, limits.secondary_window].enumerated().compactMap { index, window in
                guard let window else { return nil }
                let weekly = window.limit_window_seconds.map { $0 >= 7 * 86_400 } ?? (index == 1)
                let reset = window.reset_at.flatMap { seconds -> Date? in
                    guard seconds > 0, seconds < Date.distantFuture.timeIntervalSince1970 else { return nil }
                    return Date(timeIntervalSince1970: seconds)
                }
                return quota(id: String(index), label: weekly ? UsageLimit.Kind.weekly.label : UsageLimit.Kind.session.label,
                             used: window.used_percent, reset: reset)
            }
        case "claude":
            let usage = try decode(ClaudeUsage.self, from: data)
            let session = quota(id: "session", label: UsageLimit.Kind.session.label,
                                used: usage.five_hour?.utilization, reset: date(usage.five_hour?.resets_at))
            let weekly = quota(id: "weekly", label: UsageLimit.Kind.weekly.label,
                               used: usage.seven_day?.utilization, reset: date(usage.seven_day?.resets_at))
            return [session, weekly].compactMap { $0 }
        default:
            guard let config = try decode(GrokUsage.self, from: data).config else { return [] }
            let reset = date(config.currentPeriod?.end)
            let start = date(config.currentPeriod?.start)
            let kind = config.currentPeriod?.type
            let label: String
            switch kind {
            case "USAGE_PERIOD_TYPE_WEEKLY": label = UsageLimit.Kind.weekly.label
            case "USAGE_PERIOD_TYPE_MONTHLY": label = String(localized: "Monthly")
            default: label = String(localized: "Subscription")
            }
            let knownPeriod = start.flatMap { start in reset.map { start < $0 } } == true
            let used = config.creditUsagePercent ?? (knownPeriod ? 0 : nil)
            return [quota(id: "subscription", label: label, used: used, reset: reset)].compactMap { $0 }
        }
    }

    private func decodeHTTP(_ data: Data) throws -> [UsageHubAccount] {
        let source = try Self.decode(HTTPSource.self, from: data)
        guard source.version == 1 else { throw UsageHubError.invalidResponse }
        var accountIDs: Set<String> = []
        return source.accounts.compactMap { account in
            guard !account.id.isEmpty, accountIDs.insert(account.id).inserted else { return nil }
            var windowIDs: Set<String> = []
            let windows = account.windows.compactMap { window -> UsageHubWindow? in
                guard !window.id.isEmpty,
                      let row = Self.quota(id: window.id, label: displayText(window.label) ?? window.id,
                                           used: window.usedPercent, reset: Self.date(window.resetsAt)),
                      windowIDs.insert(window.id).inserted else { return nil }
                return row
            }
            return UsageHubAccount(id: account.id, label: displayText(account.label) ?? account.id,
                                   email: displayText(account.email), provider: displayText(account.provider), windows: windows)
        }
    }

    private static func quota(id: String, label: String, used: Double?, reset: Date?) -> UsageHubWindow? {
        guard let used, used.isFinite, used >= 0 else { return nil }
        return UsageHubWindow(id: id, label: label, usedPercent: min(100, used), resetsAt: reset)
    }

    private static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
    }

    private func displayText(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: data) else { throw UsageHubError.invalidResponse }
        return value
    }

    private struct AuthFiles: Decodable { let files: [AuthFile] }

    private struct AuthFile: Decodable {
        struct Identity: Decodable { let chatgpt_account_id: String? }

        let id: String?
        let name: String?
        let auth_index: String?
        let provider: String?
        let type: String?
        let label: String?
        let account_type: String?
        let email: String?
        let disabled: Bool?
        let success: Int?
        let failed: Int?
        let id_token: Identity?

        var identifier: String { name ?? id ?? "" }

        var isAPIKey: Bool {
            ["api_key", "apikey", "api-key"].contains(account_type?.lowercased() ?? "")
        }
    }

    private struct ProxyCall: Encodable {
        let auth_index: String
        let url: String
        let header: [String: String]
        var method = "GET"
    }

    private struct ProxyResponse: Decodable {
        let status_code: Int
        let body: String
    }

    private struct CodexUsage: Decodable {
        struct RateLimit: Decodable {
            struct Window: Decodable {
                let used_percent: Double?
                let reset_at: Double?
                let limit_window_seconds: Double?
            }
            let primary_window: Window?
            let secondary_window: Window?
        }
        let rate_limit: RateLimit?
    }

    private struct ClaudeUsage: Decodable {
        struct Window: Decodable {
            let utilization: Double?
            let resets_at: String?
        }
        let five_hour: Window?
        let seven_day: Window?
    }

    private struct GrokUsage: Decodable {
        struct Configuration: Decodable {
            struct Period: Decodable {
                let type: String?
                let start: String?
                let end: String?
            }
            let creditUsagePercent: Double?
            let currentPeriod: Period?
        }
        let config: Configuration?
    }

    private struct HTTPSource: Decodable {
        struct Account: Decodable {
            struct Window: Decodable {
                let id: String
                let label: String?
                let usedPercent: Double?
                let resetsAt: String?
            }
            let id: String
            let label: String?
            let email: String?
            let provider: String?
            let windows: [Window]
        }
        let version: Int
        let accounts: [Account]
    }
}
