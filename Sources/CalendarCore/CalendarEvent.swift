import Foundation

/// One event on the day's agenda, from Apple Calendar or the practice day.
public struct CalendarEvent: Identifiable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    /// The video call to join, found in the event's link, location or notes.
    public var link: MeetingLink?
    /// You said no to it: it's left off the agenda and never counts down.
    public var isDeclined: Bool

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, location: String? = nil,
                link: MeetingLink? = nil, isDeclined: Bool = false) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.link = link
        self.isDeclined = isDeclined
    }
}

/// A video call link and the service it belongs to.
public struct MeetingLink: Equatable, Sendable {
    public enum Provider: String, CaseIterable, Sendable {
        case zoom, meet, teams, faceTime, webex

        /// The service's own name, the same in every language.
        public var name: String {
            switch self {
            case .zoom: "Zoom"
            case .meet: "Meet"
            case .teams: "Teams"
            case .faceTime: "FaceTime"
            case .webex: "Webex"
            }
        }
    }

    public let provider: Provider
    public let url: URL

    private init(provider: Provider, url: URL) {
        self.provider = provider
        self.url = url
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The first video call link in an event's texts (its link, location, notes), in that order. Only
    /// `https` links on the services' own hosts count, so a look-alike host is never offered as Join.
    public static func find(in texts: [String?]) -> MeetingLink? {
        guard let detector else { return nil }
        for text in texts.compactMap(\.self) {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
                      let host = url.host()?.lowercased(),
                      let provider = provider(host: host, path: url.path()) else { continue }
                return MeetingLink(provider: provider, url: url)
            }
        }
        return nil
    }

    private static func provider(host: String, path: String) -> Provider? {
        func isOn(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if isOn("zoom.us") { return ["/j/", "/my/", "/w/", "/s/"].contains(where: path.hasPrefix) ? .zoom : nil }
        if host == "meet.google.com" { return path.count > 1 ? .meet : nil }
        if host == "teams.microsoft.com" || host == "teams.live.com" { return path.contains("/meet") ? .teams : nil }
        if host == "facetime.apple.com" { return path.hasPrefix("/join") ? .faceTime : nil }
        if isOn("webex.com") { return path.count > 1 ? .webex : nil }
        return nil
    }
}
