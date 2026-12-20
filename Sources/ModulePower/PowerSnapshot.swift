import Foundation
import KeepAwakeCore
import NotchCore
import PowerCore

/// Notch states for the off-screen snapshot (`PANCAKENOTCH_SNAPSHOT`): Power's ear on battery and while
/// charging, its page with and without estimates, and the no-battery desktop case.
@MainActor
public enum PowerSnapshot {
    public static let example = PowerState(onBattery: true, percent: 76, minutesToEmpty: 220, condition: "Normal")

    public static func module(state: PowerState = example, settings: (PowerSettings) -> Void = { _ in }) -> PowerModule {
        let suite = "io.github.sickpancake.PancakeNotch.power-snapshot"
        let defaults = UserDefaults(suiteName: suite) ?? UserDefaults()
        defaults.removePersistentDomain(forName: suite)
        let powerSettings = PowerSettings(defaults: defaults)
        settings(powerSettings)
        let module = PowerModule(center: PowerCenter(read: { state }), settings: powerSettings)
        module.isSnapshot = true
        return module
    }

    public static func models(layout: NotchLayout) -> [NotchViewModel] {
        func model(_ state: NotchState, _ power: PowerState, settings: (PowerSettings) -> Void = { _ in }) -> NotchViewModel {
            let model = NotchViewModel(layout: layout, state: state, arrangement: ModuleArrangement())
            model.modules = [module(state: power, settings: settings)]
            model.select("power")
            return model
        }
        let charging = PowerState(onBattery: false, percent: 76, isCharging: true, minutesToFull: 48, condition: "Normal")
        let missing = PowerState(onBattery: true, percent: nil, hasBattery: true)
        return [
            model(.compact, example),
            model(.compact, charging) { $0.earVisibility = .always },
            model(.expanded, example),
            model(.expanded, charging),
            model(.expanded, PowerState(onBattery: false, percent: 100, condition: "Normal")),
            model(.expanded, PowerState(onBattery: false, percent: 94, isCharging: true, minutesToFull: 25, condition: "Normal", lowPowerMode: true)),
            model(.expanded, PowerState(onBattery: false, percent: nil, hasBattery: false)),
            model(.expanded, missing),
        ]
    }
}
