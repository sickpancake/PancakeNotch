import Foundation
import Security

/// The two calls PancakeNotch makes to Devin (issue #55): who the key belongs to, and the sessions of
/// the last 30 days. Only `api.devin.ai`, only with the user's own key, nothing cached or stored on disk.
struct DevinCloudAPI: Sendable {
    enum Failure: Error, Equatable {
        /// Devin turned the key down: it's wrong, expired or revoked (401).
        case rejected
        /// The key is fine but may not do this, such as read sessions (403). Making a new key won't help.
        case forbidden
        /// Too many requests: wait longer before asking again.
        case slowDown
        /// Offline, a server error or an answer that doesn't read.
        case unavailable
    }

    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let base = URL(string: "https://api.devin.ai/v3")!
    /// At most this many pages of 100 sessions are read in one check.
    static let maxPages = 5

    let token: String
    var send: Send = Self.ephemeralSend

    /// No cookies, no cache, no saved credentials: an ephemeral session made once.
    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        return configuration
    }

    private static let session = URLSession(configuration: configuration)

    /// A redirect is never followed, so the key can't travel to another host.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    static let ephemeralSend: Send = { request in try await send(request, on: session) }

    /// Sends on `session` the way every request to a cloud service goes: without following redirects.
    static func send(_ request: URLRequest, on session: URLSession) async throws -> (Data, URLResponse) {
        try await session.data(for: request, delegate: NoRedirects())
    }

    /// A key that can go in a header as it is: printable ASCII without spaces, of a sane length.
    static func isPlausibleKey(_ key: String) -> Bool {
        (9...512).contains(key.utf8.count) && key.utf8.allSatisfy { $0 > 0x20 && $0 < 0x7F }
    }

    func identity() async throws(Failure) -> DevinCloudIdentity {
        try await get(Self.base.appending(path: "self"), as: DevinCloudIdentity.self)
    }

    /// `user`'s sessions (every one the key may see when nil) that changed since `since`, not archived.
    /// Asking Devin to filter keeps the answer small and needs no right to read the whole organization.
    /// `complete` is false when there were more than `maxPages` pages.
    func sessions(org: String, user: String?, since: Date) async throws(Failure) -> (items: [DevinCloudSession], complete: Bool) {
        var items: [DevinCloudSession] = []
        var cursor: String?
        for _ in 0..<Self.maxPages {
            var url = Self.base.appending(path: "organizations").appending(path: org).appending(path: "sessions")
            // Changed since, not begun since: a session started long ago that still runs or waits counts.
            // Seconds: should Devin count in milliseconds, this filters nothing and the pages still end.
            var query = [URLQueryItem(name: "first", value: "100"),
                         URLQueryItem(name: "updated_after", value: String(Int(since.timeIntervalSince1970))),
                         URLQueryItem(name: "is_archived", value: "false")]
            if let user, !user.isEmpty { query.append(URLQueryItem(name: "user_ids", value: user)) }
            if let cursor { query.append(URLQueryItem(name: "after", value: cursor)) }
            url.append(queryItems: query)
            let page = try await get(url, as: DevinCloudPage.self)
            items += page.items
            guard page.hasNextPage == true else { return (items, true) }
            // More pages, but no new way to reach them: what was read is all there is, and it's not everything.
            guard let next = page.endCursor, !next.isEmpty, next != cursor else { return (items, false) }
            cursor = next
        }
        return (items, false)
    }

    /// Sends `text` to the session as the user's next message (a quick reply).
    func message(org: String, session: String, text: String) async throws(Failure) {
        let body = (try? JSONSerialization.data(withJSONObject: ["message": text])) ?? Data()
        try await post(sessionURL(org: org, session: session).appending(path: "messages"), body: body)
    }

    /// Archives the session (Stop), which puts it to sleep; a message from Devin still wakes it.
    func archive(org: String, session: String) async throws(Failure) {
        try await post(sessionURL(org: org, session: session).appending(path: "archive"), body: Data("{}".utf8))
    }

    private func sessionURL(org: String, session: String) -> URL {
        Self.base.appending(path: "organizations").appending(path: org).appending(path: "sessions").appending(path: session)
    }

    private func post(_ url: URL, body: Data) async throws(Failure) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let response: URLResponse
        do { (_, response) = try await send(request) } catch { throw .unavailable }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return
        case 401: throw .rejected
        case 403: throw .forbidden
        case 429: throw .slowDown
        default: throw .unavailable
        }
    }

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws(Failure) -> T {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data, response: URLResponse
        do { (data, response) = try await send(request) } catch { throw .unavailable }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: break
        case 401: throw .rejected
        case 403: throw .forbidden
        case 429: throw .slowDown
        default: throw .unavailable
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(T.self, from: data) } catch { throw .unavailable }
    }
}

/// Where a cloud account's key is kept: the Mac's login Keychain, in an item of PancakeNotch's own.
/// Another app that asks for it makes macOS ask the user first.
protocol DevinTokenStore: Sendable {
    /// Nil when no key is kept; throws when the Keychain couldn't be read, which isn't the same.
    func read() throws -> String?
    func save(_ token: String) -> Bool
    /// False when a key may still be there.
    func delete() -> Bool
}

struct DevinKeychain: DevinTokenStore {
    struct Unreadable: Error { var status: OSStatus }

    /// Each cloud account has its own Keychain item.
    var service = "io.github.sickpancake.PancakeNotch.devin-cloud"
    var label = "PancakeNotch: Devin cloud"
    private static let account = "personal-access-token"

    // The login (file-based) Keychain: the data protection one needs an entitlement that unsigned
    // and ad-hoc signed builds don't have. Its items never sync to iCloud.
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: Self.account]
    }

    func read() throws -> String? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Unreadable(status: status) }
        return String(data: data, encoding: .utf8)
    }

    /// Always a new item, never a change in place: an item some other program made beforehand
    /// would keep that program's access list, and so let it read the key without macOS asking.
    /// An item that can't be removed fails the save. A save that fails puts the old key back.
    func save(_ token: String) -> Bool {
        let old = try? read()
        guard delete() else { return false }
        if add(token) { return true }
        if let old { _ = add(old) }
        return false
    }

    private func add(_ token: String) -> Bool {
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrLabel as String] = label
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func delete() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
