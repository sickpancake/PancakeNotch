import KeepAwakeCore
import NotchCore
import PowerCore
import SwiftUI

/// Where things sit in the open Power panel: a clear band beside the hardware notch, then status and
/// the two small power cards under it.
struct PowerLayout: Equatable {
    static let sidePadding: CGFloat = 20
    static let bottomPadding: CGFloat = 12

    let body: CGSize
    let bandHeight: CGFloat
    let notchWidth: CGFloat

    init(_ layout: NotchLayout) {
        body = layout.bodySize(for: .expanded)
        bandHeight = layout.geometry.notchRect.height
        notchWidth = layout.geometry.notchRect.width
    }

    var bandSideWidth: CGFloat { max(0, (body.width - notchWidth) / 2 - Self.sidePadding) }
}

/// The open Power page: charge ring, source and estimate, Battery Settings, Keep Awake settings,
/// power source and Low Power Mode.
struct PowerView: View {
    let module: PowerModule
    let layout: PowerLayout

    var body: some View {
        VStack(spacing: 0) {
            band
                .frame(height: layout.bandHeight)
                .padding(.horizontal, PowerLayout.sidePadding)
            VStack(spacing: 8) {
                PowerStateRow(module: module)
                HStack(spacing: 8) {
                    PowerInfoTile(
                        title: String(localized: "Power source", comment: "Power page card"),
                        value: sourceText,
                        detail: chargingText
                    )
                    PowerInfoTile(
                        title: String(localized: "Low Power Mode", comment: "Power page card"),
                        value: module.center.state.lowPowerMode
                            ? String(localized: "On", comment: "Low Power Mode state")
                            : String(localized: "Off", comment: "Low Power Mode state")
                    )
                }
            }
            .padding(.horizontal, PowerLayout.sidePadding)
            .padding(.bottom, PowerLayout.bottomPadding)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: layout.body.width, height: layout.body.height, alignment: .top)
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Power"))
    }

    /// The band only reserves the camera cutout; Power has no always-on switch of its own.
    private var band: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Color.clear.frame(width: layout.notchWidth)
            HStack(spacing: 0) { Spacer(minLength: 0) }
                .notchBandRightSide(width: layout.bandSideWidth)
        }
    }

    private var sourceText: String {
        let state = module.center.state
        if !state.hasBattery { return String(localized: "No battery", comment: "Power source card") }
        return state.onBattery
            ? String(localized: "Battery", comment: "Power source card")
            : String(localized: "Power adapter", comment: "Power source card")
    }

    private var chargingText: String? {
        let state = module.center.state
        guard state.hasBattery else { return nil }
        if state.isCharging { return String(localized: "Charging", comment: "Power source card detail") }
        return state.onBattery
            ? String(localized: "Draining", comment: "Power source card detail")
            : String(localized: "Not charging", comment: "Power source card detail")
    }
}

/// Ring, status, estimate/condition and the two actions.
private struct PowerStateRow: View {
    let module: PowerModule

    var body: some View {
        let state = module.center.state
        HStack(spacing: 16) {
            PowerChargeRing(state: state, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(PowerText.status(state))
                    .font(.system(size: 19, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let detail = PowerText.detail(state) {
                    Text(detail)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                HStack(spacing: 8) {
                    NotchPill(title: String(localized: "Open Battery Settings", comment: "Power page"), symbol: "arrow.up.right", prominent: true) {
                        module.openBatterySettings()
                    }
                    .accessibilityHint(Text("Opens System Settings at Battery."))
                    NotchPill(title: String(localized: "Keep Awake settings", comment: "Power page"), symbol: "cup.and.heat.waves") {
                        module.showKeepAwakeSettings()
                    }
                    .accessibilityHint(Text("Opens the Keep Awake module's settings."))
                }
                .padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The large charge ring. Missing charge is an empty ring with a dash, never zero.
struct PowerChargeRing: View {
    let state: PowerState
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = state.percent.map { min(max(Double($0) / 100, 0), 1) } ?? 0
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: size / 16)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(.white, style: StrokeStyle(lineWidth: size / 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.25), value: fraction)
            if state.isCharging, size < 40 {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.24, weight: .bold))
            } else if size < 40 {
                Image(systemName: "battery.100percent")
                    .font(.system(size: size * 0.28, weight: .semibold))
            } else {
                HStack(spacing: 1) {
                    if state.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: size * 0.15, weight: .bold))
                    }
                    Text(state.percent.map { "\($0)%" } ?? "–")
                        .font(.system(size: size * 0.2, weight: .semibold).monospacedDigit())
                        .motionContentTransition(.numericText())
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityCharge))
    }

    private var accessibilityCharge: String {
        if !state.hasBattery { return String(localized: "No battery", comment: "VoiceOver: power ring") }
        if let percent = state.percent {
            return String(localized: "Charge \(percent)%", comment: "VoiceOver: power ring")
        }
        return String(localized: "Charge unavailable", comment: "VoiceOver: power ring")
    }
}

/// One of the small cards under the status.
struct PowerInfoTile: View {
    let title: String
    let value: String
    var detail: String?
    @Environment(\.hasTranslucentBackdrop) private var translucent
    @Environment(\.hasFrostedSurfaces) private var frosted

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .bold))
                .kerning(0.7)
                .foregroundStyle(.white.opacity(0.42))
            HStack(spacing: 4) {
                Text(value)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let detail {
                    Text("· \(detail)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .background {
            let tile = RoundedRectangle(cornerRadius: 10, style: .continuous)
            if frosted {
                tile.fill(FrostedFill(isCard: true))
            } else {
                // A dark backing keeps the grey detail readable where the themed panel is translucent.
                tile.fill(translucent ? Color(white: 0.06).opacity(0.85) : .white.opacity(0.06))
            }
        }
    }
}

