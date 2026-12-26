import Foundation

/// A peek strip that ended while the notch was away from the expanded panel.
public struct PeekRecord: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var moduleID: String
    /// The one-line text the strip showed when it ended.
    public var text: String
    public var endedAt: Date

    public init(id: UUID = UUID(), moduleID: String, text: String, endedAt: Date) {
        self.id = id
        self.moduleID = moduleID
        self.text = text
        self.endedAt = endedAt
    }

    /// "12m ago", in one or two whole units like Agents' rows.
    public func timeAgo(now: Date) -> String {
        let total = Int(max(0, now.timeIntervalSince(endedAt)))
        let (value, units): (Int, Set<Duration.UnitsFormatStyle.Unit>) = switch total {
        case ..<60: (total, [.seconds])
        case ..<3_600: (total / 60 * 60, [.minutes])
        case ..<86_400: (total / 60 * 60, [.hours, .minutes])
        default: (total / 86_400 * 86_400, [.days])
        }
        let time = Duration.seconds(value).formatted(.units(allowed: units, width: .narrow))
        return String(localized: "\(time) ago", comment: "Missed peek: how long ago it ran, e.g. 12m ago")
    }
}
