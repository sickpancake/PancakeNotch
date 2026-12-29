import Foundation
import Observation

public struct UsageHub: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case cliProxyAPI, http

        public var label: String {
            switch self {
            case .cliProxyAPI: "CLIProxyAPI"
            case .http: String(localized: "HTTP quota source")
            }
        }
    }

    public let id: UUID
    public let kind: Kind
    public let name: String
    public let url: URL
    let hasToken: Bool

    static func endpoint(_ input: String, kind: Kind) -> URL? {
        guard var parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.fragment == nil, parts.query == nil else { return nil }
        let loopback = ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host)
        let scheme = parts.scheme?.lowercased()
        guard scheme == "https" || (scheme == "http" && loopback),
              parts.port.map({ (1...65_535).contains($0) }) != false else { return nil }
        parts.scheme = scheme
        parts.host = host
        if kind == .cliProxyAPI {
            var path = parts.percentEncodedPath
            while path.hasSuffix("/") { path.removeLast() }
            for suffix in ["/management.html", "/v0/management", "/v8/management"] where path.hasSuffix(suffix) {
                path.removeLast(suffix.count)
                break
            }
            parts.percentEncodedPath = path
        } else if parts.percentEncodedPath.isEmpty {
            parts.percentEncodedPath = "/"
        }
        return parts.url
    }
}

public struct UsageHubAccount: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let email: String?
    public let provider: String?
    public var windows: [UsageHubWindow] = []
    public var successfulRequests: Int?
    public var failedRequests: Int?
    public var isDisabled = false
}

public struct UsageHubWindow: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let usedPercent: Double
    public let resetsAt: Date?
}

enum UsageHubError: Error, Equatable {
    case invalidURL, invalidToken, duplicate, keychain, missingToken, rejected, invalidResponse, unavailable

    var message: String {
        switch self {
        case .invalidURL: String(localized: "Enter an HTTPS address or a local HTTP address without a query, sign-in or fragment.")
        case .invalidToken: String(localized: "Enter a valid bearer token. CLIProxyAPI requires its management key.")
        case .duplicate: String(localized: "This usage source is already connected.")
        case .keychain: String(localized: "PancakeNotch couldn't access the Keychain.")
        case .missingToken: String(localized: "The token is missing from the Keychain. Disconnect and connect again.")
        case .rejected: String(localized: "The hub refused access. Check its settings, or disconnect and connect again with the correct token.")
        case .invalidResponse: String(localized: "The hub returned an unreadable usage response.")
        case .unavailable: String(localized: "Couldn't reach the usage data. Check the hub and try again.")
        }
    }
}

@MainActor
@Observable
public final class UsageHubs {
    public struct Reading {
        public fileprivate(set) var accounts: [UsageHubAccount] = []
        public fileprivate(set) var checkedAt: Date?
        public fileprivate(set) var isRefreshing = false
        public fileprivate(set) var problem: String?
    }

    private static let defaultsKey = "agents.usageHubs"
    public private(set) var connections: [UsageHub] {
        didSet { defaults.set(try? JSONEncoder().encode(connections), forKey: Self.defaultsKey) }
    }
    public private(set) var readings: [UUID: Reading] = [:]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let read: @Sendable (UsageHub, String?) async throws -> [UsageHubAccount]
    @ObservationIgnored private let deleteAccount: @Sendable (UsageHub, String, String?) async throws -> Void
    @ObservationIgnored private let tokenStore: @MainActor (UUID) -> any UsageHubTokenStore
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    init(defaults: UserDefaults,
         read: @escaping @Sendable (UsageHub, String?) async throws -> [UsageHubAccount] = { hub, token in
             try await UsageHubAPI().accounts(hub: hub, token: token)
         },
         tokenStore: @escaping @MainActor (UUID) -> any UsageHubTokenStore = { id in
             DevinKeychain(service: "io.github.sickpancake.PancakeNotch.usage-hub",
                           label: "PancakeNotch: AI Usage hub", account: id.uuidString)
         },
         deleteAccount: @escaping @Sendable (UsageHub, String, String?) async throws -> Void = { hub, accountID, token in
             try await UsageHubAPI().disconnectAccount(accountID, hub: hub, token: token)
         }) {
        self.defaults = defaults
        self.read = read
        self.tokenStore = tokenStore
        self.deleteAccount = deleteAccount
        if let data = defaults.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([UsageHub].self, from: data) {
            connections = saved
        } else {
            connections = []
        }
    }

    /// Saves the connection before its first refresh, so an offline hub can be retried.
    public func connect(kind: UsageHub.Kind, address: String, name: String, token: String) -> String? {
        guard let url = UsageHub.endpoint(address, kind: kind) else { return UsageHubError.invalidURL.message }
        guard !connections.contains(where: { $0.kind == kind && $0.url == url }) else { return UsageHubError.duplicate.message }
        let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (kind != .cliProxyAPI || !secret.isEmpty),
              secret.utf8.allSatisfy({ (33...126).contains($0) }) else { return UsageHubError.invalidToken.message }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = url.host ?? kind.label
        let defaultName = url.port.map { "\(host):\($0)" } ?? host
        let hub = UsageHub(id: UUID(), kind: kind, name: title.isEmpty ? defaultName : title,
                           url: url, hasToken: !secret.isEmpty)
        if hub.hasToken, !tokenStore(hub.id).save(secret) { return UsageHubError.keychain.message }
        connections.append(hub)
        refresh(hub)
        return nil
    }

    public func disconnect(_ hub: UsageHub) -> String? {
        guard connections.contains(hub) else { return nil }
        if hub.hasToken, !tokenStore(hub.id).delete() { return UsageHubError.keychain.message }
        tasks.removeValue(forKey: hub.id)?.cancel()
        readings.removeValue(forKey: hub.id)
        connections.removeAll { $0.id == hub.id }
        return nil
    }

    /// Takes one linked account off a CLIProxyAPI hub, then removes it from the reading here.
    public func disconnect(_ account: UsageHubAccount, from hub: UsageHub) async -> String? {
        guard connections.contains(hub), hub.kind == .cliProxyAPI else { return nil }
        let token: String?
        do {
            token = hub.hasToken ? try tokenStore(hub.id).read() : nil
        } catch {
            readings[hub.id, default: Reading()].problem = UsageHubError.keychain.message
            return UsageHubError.keychain.message
        }
        guard !hub.hasToken || token != nil else {
            readings[hub.id, default: Reading()].problem = UsageHubError.missingToken.message
            return UsageHubError.missingToken.message
        }
        do {
            // A refresh already in flight can have read the account before the hub forgets it.
            tasks.removeValue(forKey: hub.id)?.cancel()
            readings[hub.id]?.isRefreshing = false
            try await deleteAccount(hub, account.id, token)
            readings[hub.id]?.accounts.removeAll { $0.id == account.id }
            readings[hub.id]?.problem = nil
            return nil
        } catch {
            let message = (error as? UsageHubError ?? .unavailable).message
            readings[hub.id, default: Reading()].problem = message
            return message
        }
    }

    public func refreshAll() {
        connections.forEach(refresh)
    }

    public func refresh(_ hub: UsageHub) {
        guard connections.contains(hub), tasks[hub.id] == nil else { return }
        let token: String?
        do {
            token = hub.hasToken ? try tokenStore(hub.id).read() : nil
        } catch {
            readings[hub.id, default: Reading()].problem = UsageHubError.keychain.message
            return
        }
        guard !hub.hasToken || token != nil else {
            readings[hub.id, default: Reading()].problem = UsageHubError.missingToken.message
            return
        }
        readings[hub.id, default: Reading()].problem = nil
        readings[hub.id, default: Reading()].isRefreshing = true
        tasks[hub.id] = Task { [weak self, read] in
            do {
                let accounts = try await read(hub, token)
                guard !Task.isCancelled, let self else { return }
                readings[hub.id] = Reading(accounts: accounts, checkedAt: .now)
            } catch {
                guard !Task.isCancelled, let self else { return }
                readings[hub.id, default: Reading()].isRefreshing = false
                readings[hub.id, default: Reading()].problem = (error as? UsageHubError ?? .unavailable).message
            }
            self?.tasks.removeValue(forKey: hub.id)
        }
    }

    func waitForRefresh(_ hub: UsageHub) async {
        await tasks[hub.id]?.value
    }

    func stop() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        readings = [:]
    }
}

protocol UsageHubTokenStore {
    func read() throws -> String?
    func save(_ token: String) -> Bool
    func delete() -> Bool
}
