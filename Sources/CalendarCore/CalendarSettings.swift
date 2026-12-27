import Foundation
import Observation

public enum CalendarPage: String, Sendable {
    case upNext, timeline, week
}

/// Calendar's options in the app window (Modules page). Stored in `UserDefaults`.
@MainActor
@Observable
public final class CalendarSettings {
    /// Off until you turn it on: nothing about your day shows before you ask for it.
    public var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: "calendar.enabled") } }
    public var hiddenIDs: Set<String> { didSet { defaults.set(Array(hiddenIDs), forKey: "calendar.hidden") } }
    public var page: CalendarPage { didSet { defaults.set(page.rawValue, forKey: "calendar.page") } }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: "calendar.enabled") as? Bool ?? false
        hiddenIDs = Set(defaults.stringArray(forKey: "calendar.hidden") ?? [])
        page = defaults.string(forKey: "calendar.page").flatMap(CalendarPage.init) ?? .upNext
    }
}
