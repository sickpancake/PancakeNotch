import Foundation

/// One event on the day's agenda, from Apple Calendar or the practice day.
public struct CalendarEvent: Identifiable, Equatable, Sendable {
    public let id: String
    let calendarID: String?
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
                link: MeetingLink? = nil, isDeclined: Bool = false, calendarID: String? = nil) {
        self.id = id
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.link = link
        self.isDeclined = isDeclined
    }
}

/// Fetched for one open occurrence. The agenda never keeps the notes.
public struct CalendarDetails: Sendable {
    public let calendarName: String
    public let location: AttributedString
    public let notes: AttributedString
    public let url: URL?
    let meeting: MeetingLink?

    public static func practice(for event: CalendarEvent) -> CalendarDetails {
        let sync = event.id == "practice.sync"
        return CalendarDetails(event: event, calendarName: String(localized: "Practice calendar"),
                               notes: sync ? String(localized: "Review the new designs and pick a direction for the next round.") : nil,
                               url: sync ? URL(string: "https://example.com/designs") : nil)
    }

    init(event: CalendarEvent, calendarName: String, notes: String?, url: URL?) {
        self.calendarName = calendarName
        let call = event.link ?? MeetingLink.find(in: [notes])
        meeting = call
        self.url = url.flatMap { Self.isWebLink($0) && $0 != call?.url ? $0 : nil }
        location = Self.linked(event.location, excluding: call)
        self.notes = Self.linked(notes, excluding: call)
    }

    func contains(_ link: URL) -> Bool {
        url == link || notes.runs.contains { $0.link == link } || location.runs.contains { $0.link == link }
    }

    private static func isWebLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.host()?.isEmpty == false && url.user == nil && url.password == nil
    }

    private static func linked(_ value: String?, excluding call: MeetingLink?) -> AttributedString {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty, let detector = MeetingLink.detector else { return AttributedString(text) }
        var result = AttributedString()
        var start = text.startIndex
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, isWebLink(url), let range = Range(match.range, in: text) else { continue }
            result += AttributedString(text[start..<range.lowerBound])
            if let call, url == call.url {
                // Join already shows the service. Keep the meeting token out of the text.
                if range == text.startIndex..<text.endIndex { return AttributedString() }
                result += AttributedString(call.provider.name)
            } else {
                var link = AttributedString(text[range])
                link.link = url
                result += link
            }
            start = range.upperBound
        }
        result += AttributedString(text[start...])
        return result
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

    fileprivate static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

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
