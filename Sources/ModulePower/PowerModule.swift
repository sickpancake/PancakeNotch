import AppKit
import KeepAwakeCore
import NotchCore
import Observation
import PowerCore
import SwiftUI

/// Power in the notch: the Mac's charge beside the notch when the user wants it there, and a page with
/// the ring, time estimate, condition and Low Power Mode. It reads the shared center; IOKit does the telling.
@MainActor
@Observable
public final class PowerModule: NotchModule {
    public let center: PowerCenter
    public let settings: PowerSettings

    @ObservationIgnored public private(set) weak var notch: NotchViewModel?
    /// Rendering off-screen: no live refresh.
    @ObservationIgnored public var isSnapshot = false
    /// Practice cards and previews without a notch can still send the user to Keep Awake's settings.
    @ObservationIgnored public var openKeepAwakeSettings: (() -> Void)?
    @ObservationIgnored private var observationGeneration = 0

    public init(center: PowerCenter, settings: PowerSettings) {
        self.center = center
        self.settings = settings
    }

    public var moduleID: String { "power" }
    public var title: String { String(localized: "Power", comment: "Module name") }
    public var symbol: String { "battery.75percent" }

    public var menuStatus: String? {
        let state = center.state
        guard state.hasBattery else { return String(localized: "No battery", comment: "Module Menu status: no internal battery") }
        guard let percent = state.percent else { return String(localized: "Charge unavailable", comment: "Module Menu status") }
        return state.isCharging
            ? String(localized: "\(percent)% · Charging", comment: "Module Menu status")
            : "\(percent)%"
    }

    public var isActive: Bool {
        PowerRules.showsEar(visibility: settings.earVisibility, belowPercent: settings.earBelowPercent, state: center.state)
    }

    public var accessibilityStatus: String? {
        center.state.hasBattery ? PowerText.spoken(center.state) : String(localized: "No battery", comment: "VoiceOver: no internal battery")
    }

    public func attach(to notch: NotchViewModel?) {
        observationGeneration += 1
        self.notch = notch
        guard notch != nil else { return }
        observe()
        notch?.activityChanged()
    }

    public func expandedView(layout: NotchLayout) -> AnyView {
        AnyView(PowerView(module: self, layout: PowerLayout(layout)))
    }

    public var earConfiguration: CompactEarConfiguration? { CompactEarConfiguration(placement: .byRank) }

    public func compactEars(layout: NotchLayout) -> CompactEars? {
        CompactEars(main: AnyView(PowerEar(module: self, width: layout.compactEarContentWidth, height: layout.geometry.compactHeight)))
    }

    public func homeWidget(_ kind: HomeWidgetKind, size: HomeWidgetSize, context: HomeWidgetContext) -> AnyView? {
        guard kind == .battery, kind.supports(size) else { return nil }
        return AnyView(PowerHomeWidget(module: self, size: size, isLive: context.isLive))
    }

    /// The Home widget selects this module already; Power has one page, nothing further to choose.
    public func openedFromHome(_ kind: HomeWidgetKind) {}

    /// Re-checks the ear whenever the reading or its setting changes. Observation only: no polling.
    private func observe() {
        let generation = observationGeneration
        withObservationTracking {
            _ = isActive
            _ = center.state
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.notch != nil, self.observationGeneration == generation else { return }
                self.notch?.activityChanged()
                self.observe()
            }
        }
    }

    /// Runs a control's action: using the notch keeps it open like the other modules.
    func user(_ action: () -> Void) {
        notch?.userInteracted()
        action()
    }

    func openBatterySettings() {
        user { NSWorkspace.shared.open(PowerText.batterySettingsURL) }
    }

    func showKeepAwakeSettings() {
        notch?.userInteracted()
        if let notch {
            notch.openModuleCard("keepAwake")
        } else {
            openKeepAwakeSettings?()
        }
    }
}

public extension PowerModule {
    /// A practice copy for the Modules page: 76% on battery, time and condition filled in.
    static func practice() -> PowerModule {
        let settings = PowerSettings.user ?? PowerSettings(defaults: UserDefaults(suiteName: "PracticePower") ?? .standard)
        let state = PowerState(onBattery: true, percent: 76, minutesToEmpty: 220, condition: "Normal")
        return PowerModule(center: PowerCenter(read: { state }), settings: settings)
    }
}
