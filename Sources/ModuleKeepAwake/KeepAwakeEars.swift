import KeepAwakeCore
import NotchCore
import SwiftUI

/// Keep Awake's compact ear: the cup, inside a draining ring while a timed session runs, with the rounded
/// time left ("25m") beside it when the ear isn't shared. The ring is drawn by the render server; the text
/// ticks once a minute only while on screen and compact (`KeepAwakeModule.earTicks`).
struct KeepAwakeEar: View {
    let module: KeepAwakeModule
    let width: CGFloat
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let center = module.center
        Group {
            if let end = center.session?.end {
                if module.earTicks {
                    let left = max(0, end.timeIntervalSince(center.now))
                    TimelineView(.periodic(from: end.addingTimeInterval(-((left / 60).rounded(.up) + 1) * 60), by: 60)) { context in
                        timedFace(now: context.date)
                    }
                } else {
                    timedFace(now: center.now)
                }
            } else {
                // Dim while off (the short shrink after a click, a strip after it ended): the bright cup
                // means it keeps the Mac awake.
                Image(systemName: KeepAwakeDial.symbol(center))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(center.isHolding ? 0.9 : 0.45))
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    private func timedFace(now: Date) -> some View {
        let label = Self.timeText(for: module.center, at: now)
        return ViewThatFits(in: .horizontal) {
            if let label {
                HStack(spacing: 2) {
                    KeepAwakeDial(module: module, size: 13, lineWidth: 1.5, cupScale: 0.46)
                    Text(label)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .fixedSize()
                        .motionContentTransition(.numericText())
                        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.2), value: label)
                }
                .padding(.horizontal, 2)
            }
            KeepAwakeDial(module: module, size: 17, lineWidth: 1.5, cupScale: 0.46)
        }
    }

    @MainActor
    static func timeText(for center: KeepAwakeCenter, at now: Date) -> String? {
        guard let left = center.remaining(at: now) else { return nil }
        return KeepAwakeText.earLeft(left)
    }
}

extension KeepAwakeModule {
    /// The ear's remaining time may change (once a minute): compact, awake, on screen, and a timed session runs.
    var earTicks: Bool {
        pageTicks && notch?.state == .compact && notch?.earsAsleep == false
    }
}

/// The strip under the compact notch: Keep Awake stopped by itself (the time ran out, the battery is low), it
/// keeps going on a low battery, or it came back on when you plugged in. Hovering or clicking it opens the page.
struct KeepAwakePeek: View {
    let reason: KeepAwakeNotice
    var comesBack = false

    var body: some View {
        let text = KeepAwakeModule.stripText(reason, comesBack: comesBack)
        ViewThatFits(in: .horizontal) {
            line(text.title, text.detail)
            line(text.title, nil)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text.spoken))
    }

    private var symbol: String {
        switch reason {
        case .batteryLow, .batteryLowKeepsGoing, .plugInSoon: "battery.25"
        case .backOn: "cup.and.heat.waves.fill"
        case .timeUp: "cup.and.heat.waves"
        }
    }

    private func line(_ title: String, _ detail: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}
