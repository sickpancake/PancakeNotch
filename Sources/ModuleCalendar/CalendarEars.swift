import CalendarCore
import NotchCore
import SwiftUI

/// The countdown ring, drawn by the render server: nothing ticks. Empty track when nothing counts down.
struct CalendarRing: View {
    let module: CalendarModule
    let event: CalendarEvent
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        let center = module.center
        DrainingRing(plan: module.ringPlan(for: event), epoch: center.clockEpoch, lineWidth: lineWidth,
                     isSnapshot: module.isSnapshot, now: { center.now })
            .frame(width: size, height: size)
    }
}

/// Calendar's own ear: the ring and the minutes left ("9m"), or a camera once the call started without you.
struct CalendarEar: View {
    let module: CalendarModule
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let center = module.center
        HStack(spacing: 5) {
            switch center.phase {
            case .soon(let event), .imminent(let event):
                let minutes = Text(CalendarText.ear(minutes: center.minutesLeft ?? 1))
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .motionContentTransition(.numericText(countsDown: true))
                    .lineLimit(1)
                    .fixedSize()
                // An ear shared with "+n" is narrower: the minutes alone, then the ring alone.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        CalendarRing(module: module, event: event, size: 13, lineWidth: 2)
                        minutes
                    }
                    minutes
                    CalendarRing(module: module, event: event, size: 13, lineWidth: 2)
                }
            case .waiting:
                Image(systemName: "video.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .transition(.opacity)
            case .idle:
                // The short shrink after a click while nothing is due.
                Image(systemName: module.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: center.phase)
        .frame(width: width, height: height)
        .foregroundStyle(.white)
        .accessibilityHidden(true)
    }
}

/// The strip under the compact notch: a minute before the event, and when a call started without you.
/// Hovering or clicking it opens the page, where Join is.
struct CalendarPeek: View {
    let text: (title: String, detail: String, spoken: String)
    let waits: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(truncates: false)
            line(truncates: true)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text.spoken))
    }

    private func line(truncates: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: waits ? "video.fill" : "calendar")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text(text.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize(horizontal: !truncates, vertical: false)
            Text(text.detail)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .fixedSize()
        }
    }
}
