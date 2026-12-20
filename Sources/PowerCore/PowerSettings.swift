import Foundation
import KeepAwakeCore
import Observation

/// When the charge shows beside the notch.
public enum PowerEarVisibility: String, CaseIterable, Sendable {
    case always, onBattery, belowPercent, never
}

/// The Power module's options, stored in `UserDefaults`.
@MainActor
@Observable
public final class PowerSettings {
    public var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: Keys.enabled) } }
    public var earVisibility: PowerEarVisibility { didSet { defaults.set(earVisibility.rawValue, forKey: Keys.earVisibility) } }
    /// The level for `belowPercent` (10, 20, 30 or 50).
    public var earBelowPercent: Int { didSet { defaults.set(earBelowPercent, forKey: Keys.earBelowPercent) } }

    public static let percentChoices = [10, 20, 30, 50]

    @ObservationIgnored let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        earVisibility = defaults.string(forKey: Keys.earVisibility).flatMap(PowerEarVisibility.init(rawValue:)) ?? .onBattery
        earBelowPercent = Self.closestChoice(to: defaults.object(forKey: Keys.earBelowPercent) as? Int ?? 20)
        if defaults == UserDefaults.standard { Self.user = self }
    }

    /// The user's own settings (the standard defaults), once they exist: practice copies show them.
    public private(set) static weak var user: PowerSettings?

    static func closestChoice(to percent: Int) -> Int {
        percentChoices.min { abs($0 - percent) < abs($1 - percent) } ?? 20
    }

    private enum Keys {
        static let enabled = "power.enabled"
        static let earVisibility = "power.earVisibility"
        static let earBelowPercent = "power.earBelowPercent"
    }
}

/// Pure display rules, unit-tested without IOKit.
public enum PowerRules {
    public static func showsEar(visibility: PowerEarVisibility, belowPercent: Int, state: PowerState) -> Bool {
        guard state.hasBattery, let percent = state.percent else { return false }
        return switch visibility {
        case .always: true
        case .onBattery: state.onBattery
        case .belowPercent: percent <= belowPercent
        case .never: false
        }
    }
}
