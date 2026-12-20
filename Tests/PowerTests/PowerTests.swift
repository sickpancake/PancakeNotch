import AppKit
import Foundation
import IOKit.ps
@testable import ModulePower
import NotchCore
import PowerCore
import SwiftUI
import Testing
@testable import KeepAwakeCore

@MainActor
struct PowerTests {
    private func battery(current: Int = 76, max: Int = 100, charging: Bool = false,
                         empty: Int? = nil, full: Int? = nil, condition: String? = "Normal") -> [String: Any] {
        var description: [String: Any] = [
            kIOPSCurrentCapacityKey: current,
            kIOPSMaxCapacityKey: max,
            kIOPSIsChargingKey: charging,
        ]
        if let empty { description[kIOPSTimeToEmptyKey] = empty }
        if let full { description[kIOPSTimeToFullChargeKey] = full }
        if let condition { description[kIOPSBatteryHealthConditionKey] = condition }
        return description
    }

    @Test func readsBatteryEstimateAndCondition() {
        let state = PowerState.make(onBattery: true, battery: battery(empty: 220), lowPowerMode: false)
        #expect(state.percent == 76)
        #expect(state.hasBattery)
        #expect(state.onBattery)
        #expect(!state.isCharging)
        #expect(state.minutesToEmpty == 220)
        #expect(state.condition == "Normal")
        #expect(PowerText.detail(state) == "About 3 h 40 min left · Condition Normal")
    }

    @Test func readsPluggedInCharging() {
        let state = PowerState.make(onBattery: false, battery: battery(charging: true, full: 48), lowPowerMode: false)
        #expect(!state.onBattery)
        #expect(state.isCharging)
        #expect(state.minutesToFull == 48)
        #expect(PowerText.status(state) == "Plugged in")
        #expect(PowerText.detail(state) == "About 48 min to full · Condition Normal")
    }

    @Test func noBatteryIsNotZeroPercent() {
        let state = PowerState.make(onBattery: false, battery: nil, lowPowerMode: false)
        #expect(!state.hasBattery)
        #expect(state.percent == nil)
        #expect(PowerText.status(state) == "No battery")
        #expect(PowerText.percent(state) == "–")
        #expect(PowerText.spoken(state) == "No battery")
    }

    @Test func missingPercentKeepsBatteryPresent() {
        var description = battery()
        description.removeValue(forKey: kIOPSCurrentCapacityKey)
        let state = PowerState.make(onBattery: true, battery: description, lowPowerMode: false)
        #expect(state.hasBattery)
        #expect(state.percent == nil)
        #expect(PowerText.detail(state)?.contains("Condition Normal") == true)
        #expect(PowerText.percent(state) == "–")
        #expect(PowerText.spoken(state).contains("charge unavailable"))
    }

    @Test func missingChargeIsSpokenOnce() {
        let state = PowerState(onBattery: true, percent: nil, hasBattery: true)
        #expect(PowerText.detail(state) == "Charge unavailable")
        #expect(PowerText.spoken(state) == "On battery, charge unavailable")
    }

    @Test func missingChargeKeepsItsConditionInVoiceOver() {
        let state = PowerState(onBattery: true, percent: nil, hasBattery: true, condition: "Normal")
        #expect(PowerText.spoken(state) == "On battery, charge unavailable, Condition Normal")
    }

    @Test func calculatingTimeIsMissingNotInvented() {
        let state = PowerState.make(onBattery: true, battery: battery(empty: -1, condition: nil), lowPowerMode: false)
        #expect(state.minutesToEmpty == nil)
        #expect(PowerText.detail(state) == nil)
    }

    @Test func lowPowerModeReadsThrough() {
        let state = PowerState.make(onBattery: true, battery: battery(), lowPowerMode: true)
        #expect(state.lowPowerMode)
    }

    @Test func earVisibilityRules() {
        let battery20 = PowerState(onBattery: true, percent: 20)
        let plugged20 = PowerState(onBattery: false, percent: 20, isCharging: true)
        let noBattery = PowerState(onBattery: false, percent: nil, hasBattery: false)
        #expect(PowerRules.showsEar(visibility: .always, belowPercent: 20, state: battery20))
        #expect(!PowerRules.showsEar(visibility: .always, belowPercent: 20, state: noBattery))
        #expect(!PowerRules.showsEar(visibility: .always, belowPercent: 20, state: PowerState(onBattery: true, percent: nil, hasBattery: true)))
        #expect(PowerRules.showsEar(visibility: .onBattery, belowPercent: 20, state: battery20))
        #expect(!PowerRules.showsEar(visibility: .onBattery, belowPercent: 20, state: plugged20))
        #expect(PowerRules.showsEar(visibility: .belowPercent, belowPercent: 20, state: plugged20))
        #expect(!PowerRules.showsEar(visibility: .belowPercent, belowPercent: 20, state: PowerState(onBattery: true, percent: 21)))
        #expect(!PowerRules.showsEar(visibility: .never, belowPercent: 20, state: battery20))
    }

    @Test func moduleActivityFollowsSettingsAndState() throws {
        let state = PowerState(onBattery: true, percent: 76)
        let suite = "PowerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = PowerSettings(defaults: defaults)
        let center = PowerCenter(read: { state })
        let module = PowerModule(center: center, settings: settings)
        settings.earVisibility = .onBattery
        #expect(module.isActive)
        settings.earVisibility = .never
        #expect(!module.isActive)
        settings.earVisibility = .belowPercent
        settings.earBelowPercent = 80
        #expect(module.isActive)
    }

    @Test func settingsPersistAndSnapToOfferedPercents() throws {
        let suite = "PowerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = PowerSettings(defaults: defaults)
        settings.earVisibility = .belowPercent
        settings.earBelowPercent = 50
        #expect(PowerSettings(defaults: defaults).earVisibility == .belowPercent)
        #expect(PowerSettings(defaults: defaults).earBelowPercent == 50)
        defaults.set(37, forKey: "power.earBelowPercent")
        #expect(PowerSettings(defaults: defaults).earBelowPercent == 30)
    }

    @Test(arguments: [false, true])
    func infoTileKeepsADarkBackingOverBrightWindows(frosted: Bool) throws {
        let sample = PowerInfoTile(title: "Power source", value: "Battery", detail: "Draining")
            .environment(\.hasTranslucentBackdrop, true)
            .environment(\.hasFrostedSurfaces, frosted)
            .frame(width: 160, height: 42)
            .background(.white)
        let renderer = ImageRenderer(content: sample)
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        var brightest: CGFloat = 0
        for x in [image.pixelsWide - 24, image.pixelsWide - 8] {
            for y in [4, image.pixelsHigh - 5] {
                let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                brightest = max(brightest, color.redComponent)
            }
        }
        // The old translucent white card is nearly invisible over a bright window (red ~= 1).
        #expect(brightest < 0.65)
    }

    @Test func durationFormat() {
        #expect(PowerText.duration(220) == "3 h 40 min")
        #expect(PowerText.duration(120) == "2 h")
        #expect(PowerText.duration(48) == "48 min")
    }
}
