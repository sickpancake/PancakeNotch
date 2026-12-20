#if PANCAKENOTCH_INTERNAL_TESTING
import Foundation
import KeepAwakeCore
import notify

/// A pretend battery for trying Keep Awake's low-battery rules and Power by hand on a full battery
/// (testing builds only, Package.swift). With `PANCAKENOTCH_FAKE_BATTERY=/file`, both read the battery
/// from that file ("battery 8", "plugged 100 charging full=48", or "none" for a desktop) instead of IOKit.
/// `missing` as the percent keeps the battery present with an unknown charge; `empty=220`, `full=48`,
/// `condition=Normal` and `lowpower` fill Power's details. Write the file, then post `notification`
/// (`notifyutil -p <name>`), and the app reads it again: no polling.
enum FakeBattery {
    static let notification = "io.github.sickpancake.PancakeNotch.fakeBattery"

    static var path: String? { ProcessInfo.processInfo.environment["PANCAKENOTCH_FAKE_BATTERY"] }

    /// The pretend battery; plugged in at 100% until the file says otherwise.
    static func read(_ path: String) -> PowerState {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        func value(_ key: String) -> String? {
            words.first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
        }
        func minutes(_ key: String) -> Int? {
            value(key).flatMap(Int.init).flatMap { $0 >= 0 ? $0 : nil }
        }
        if words.first == "none" {
            return PowerState(onBattery: false, percent: nil, hasBattery: false, lowPowerMode: words.contains("lowpower"))
        }
        let percent = words.count > 1 ? Int(words[1]).map { min(max($0, 0), 100) } : nil
        return PowerState(
            onBattery: words.first == "battery",
            percent: percent ?? (words.count > 1 && words[1] == "missing" ? nil : 100),
            hasBattery: true,
            isCharging: words.contains("charging"),
            minutesToEmpty: minutes("empty"),
            minutesToFull: minutes("full"),
            condition: value("condition"),
            lowPowerMode: words.contains("lowpower")
        )
    }

    @MainActor private static var token: Int32 = 0

    /// Calls `changed` on the main thread each time the script says the pretend battery changed.
    @MainActor static func watch(_ changed: @escaping @MainActor () -> Void) {
        notify_register_dispatch(notification, &token, .main) { _ in MainActor.assumeIsolated { changed() } }
    }
}
#endif
