import AgentsCore
import NotchCore
import SwiftUI

/// A still mark for a thread's status (nothing moves, in the list or the ear), in its color: a blue dotted
/// circle while it works, an orange disc with "!" when it needs you, and an outlined circle with a check
/// (green), a stop square (gray) or an x (red) for done, stopped and error.
struct AgentMark: View {
    let status: AgentStatus
    let size: CGFloat

    var body: some View {
        Group {
            switch status {
            case .needsYou:
                Image(systemName: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, StatusColors.color(for: status))
            case .working:
                Image(systemName: "ellipsis.circle").foregroundStyle(StatusColors.color(for: status))
            case .done:
                Image(systemName: "checkmark.circle").foregroundStyle(StatusColors.color(for: status))
            case .stopped:
                Image(systemName: "stop.circle").foregroundStyle(StatusColors.color(for: status))
            case .failed:
                Image(systemName: "xmark.circle").foregroundStyle(StatusColors.color(for: status))
            }
        }
        .font(.system(size: size * 0.92, weight: .regular))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The compact ear: the most urgent thing as a mark and a number. Nothing here moves.
struct AgentsEar: View {
    let module: AgentsModule

    var body: some View {
        if let attention = module.center.attention {
            HStack(spacing: 2) {
                AgentMark(status: attention.status, size: 13)
                Text(attention.count > 9 ? "9+" : "\(attention.count)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(AgentsText.spoken(attention)))
        } else {
            // The short shrink after a click while nothing is going on.
            Image(systemName: module.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .accessibilityHidden(true)
        }
    }
}

/// The strip under the compact notch when a thread needs you or finishes: its tool, project and what happened.
struct AgentsPeek: View {
    let alert: AgentAlert

    var body: some View {
        let text = AgentsText.peek(alert)
        let detail = AgentsText.peekDetail(alert)
        HStack(spacing: 6) {
            Image(systemName: alert.thread.tool.symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            Text(text.subject)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .truncationMode(.tail)
            Text(text.verb)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize()
                .layoutPriority(1)
            // What it changed gives way first, so the project's name stays readable.
            if let detail {
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([text.subject, text.verb, alert.thread.doneSummary.flatMap { detail == nil ? nil : AgentsText.spoken($0) }]
            .compactMap { $0 }.joined(separator: " ")))
    }
}
