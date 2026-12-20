import Foundation
import KeepAwakeCore

/// Words shared by Power's ear, Home widget and page.
public enum PowerText {
    /// System Settings › Battery on macOS 15+.
    public static let batterySettingsURL = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!

    public static func percent(_ state: PowerState) -> String {
        if let percent = state.percent { return "\(percent)%" }
        return "–"
    }

    public static func status(_ state: PowerState) -> String {
        if !state.hasBattery { return String(localized: "No battery", comment: "Power status") }
        return state.onBattery
            ? String(localized: "On battery", comment: "Power status")
            : String(localized: "Plugged in", comment: "Power status")
    }

    /// Time left or time to full when macOS has one, then the condition. Never an invented estimate.
    public static func detail(_ state: PowerState) -> String? {
        detail(state, missingChargeFallback: true)
    }

    private static func detail(_ state: PowerState, missingChargeFallback: Bool) -> String? {
        guard state.hasBattery else {
            return String(localized: "This Mac has no internal battery", comment: "Power detail")
        }
        var pieces: [String] = []
        if state.onBattery, let minutes = state.minutesToEmpty {
            pieces.append(String(localized: "About \(duration(minutes)) left", comment: "Power: battery time remaining"))
        } else if state.isCharging, let minutes = state.minutesToFull {
            pieces.append(String(localized: "About \(duration(minutes)) to full", comment: "Power: time until charged"))
        }
        if let condition = state.condition, !condition.isEmpty {
            pieces.append(String(localized: "Condition \(condition)", comment: "Power: battery condition"))
        }
        if pieces.isEmpty, state.percent == nil, missingChargeFallback {
            return String(localized: "Charge unavailable", comment: "Power detail: macOS doesn't know the battery level")
        }
        return pieces.isEmpty ? nil : pieces.joined(separator: " · ")
    }

    public static func spoken(_ state: PowerState) -> String {
        if !state.hasBattery { return status(state) }
        let charge = state.percent.map { "\($0)%" } ?? String(localized: "charge unavailable", comment: "Power: spoken missing charge")
        let base = "\(status(state)), \(charge)"
        return detail(state, missingChargeFallback: false).map { base + ", " + $0 } ?? base
    }

    /// "3 h 40 min", "2 h", or "45 min".
    public static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours > 0, rest > 0 { return "\(hours) h \(rest) min" }
        if hours > 0 { return "\(hours) h" }
        return "\(rest) min"
    }

    public static func batterySymbol(_ state: PowerState) -> String {
        guard state.hasBattery else { return "battery.0percent" }
        if state.isCharging { return "battery.100percent.bolt" }
        switch state.percent ?? 100 {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
