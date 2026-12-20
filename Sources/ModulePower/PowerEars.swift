import NotchCore
import PowerCore
import SwiftUI

/// Power's compact ear: the percent, with the bolt glyph while charging. It keeps the
/// same frame through power-source flaps; only the glyphs and digits change.
struct PowerEar: View {
    let module: PowerModule
    let width: CGFloat
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = module.center.state
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                if state.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Text(state.percent.map { "\($0)%" } ?? "–")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .fixedSize()
                    .motionContentTransition(.numericText())
            }
            HStack(spacing: 1) {
                if state.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Text(state.percent.map { "\($0)%" } ?? "–")
                    .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .fixedSize()
                    .motionContentTransition(.numericText())
            }
        }
        .frame(width: width, height: height)
        // Only the percent animates: a flaky charger flipping source state doesn't make the ear flash.
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.2), value: state.percent)
        .accessibilityHidden(true)
    }
}
