import KeepAwakeCore
import NotchCore
import PowerCore
import SwiftUI

/// Home's Battery widget, now owned by Power: Small shows charge and source; Medium adds a ring.
struct PowerHomeWidget: View {
    let module: PowerModule
    let size: HomeWidgetSize
    let isLive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let power = module.center.state
        Group {
            switch size {
            case .small, .large:
                HomeSmallFace(caption: Self.shortSource(power)) {
                    Image(systemName: PowerText.batterySymbol(power))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                } value: {
                    Text(PowerText.percent(power))
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .motionContentTransition(.numericText(value: Double(power.percent ?? 0)))
                }
            case .medium:
                HStack(spacing: 10) {
                    PowerChargeRing(state: power, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(PowerText.percent(power))
                            .font(.system(size: 19, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .motionContentTransition(.numericText(value: Double(power.percent ?? 0)))
                        Text(Self.source(power))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.25), value: power.percent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(PowerText.spoken(power)))
        .accessibilityHint(Text("Opens Power."))
        .onAppear {
            guard isLive, !module.isSnapshot else { return }
            module.center.refresh()
        }
    }

    /// Small's caption, short enough for the cell beside the battery symbol.
    private static func shortSource(_ power: PowerState) -> String {
        if !power.hasBattery { return String(localized: "No battery", comment: "Small Battery widget") }
        return power.onBattery ? String(localized: "Battery", comment: "Small Battery widget: running on battery")
            : String(localized: "Plugged in", comment: "Battery widget")
    }

    private static func source(_ power: PowerState) -> String {
        PowerText.status(power)
    }
}
