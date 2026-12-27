import AgentsCore
import NotchCore
import SwiftUI

/// The right column: the range switch, then the tokens, what they're worth and the models they went to.
struct AIUsageTotals: View {
    let center: UsageCenter
    var snapshotModelTip: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RangeSwitch(center: center)
                .padding(.bottom, 2)
            if center.selectedAccount?.tool == .devin {
                DevinNumbers(usage: center.devinUsage, range: center.range)
            } else if let progress = center.firstReadProgress {
                Text("Reading your history… \(Int(progress * 100))%")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 6)
            } else {
                numbers(center.totals)
            }
        }
    }

    @ViewBuilder
    private func numbers(_ totals: UsageTotals) -> some View {
        Text("\(AIUsageText.tokens(totals.tokens)) tokens")
            .font(.system(size: 22, weight: .semibold))
            .lineLimit(1)
            .motionContentTransition(.numericText())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: totals.tokens)
        Text(AIUsageText.money(totals.cost, label: center.moneyLabel, paysPerToken: center.paysPerToken))
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
        if totals.tokens > 0 {
            Text("Models used")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .padding(.top, 4)
                // The bar says it with its shares.
                .accessibilityHidden(true)
            ModelBar(totals: totals, snapshotTip: snapshotModelTip)
                .padding(.bottom, 4)
                // Its tip hangs over the line below.
                .zIndex(1)
        }
        if totals.unpricedTokens > 0 {
            Text("Some models have no known price")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
    }
}

/// Devin cloud's range: the ACUs its sessions used, how many sessions, and the ones that used most.
/// Sessions count on the day they began.
private struct DevinNumbers: View {
    let usage: DevinCloudUsage?
    let range: UsageRange
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let usage {
            let acus = usage.acus(in: range)
            let count = usage.sessions(in: range).count
            Text("\(AIUsageText.acus(acus)) ACUs")
                .font(.system(size: 22, weight: .semibold))
                .lineLimit(1)
                .motionContentTransition(.numericText(value: acus))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: acus)
            Text(count == 1 ? String(localized: "In 1 cloud session") : String(localized: "In \(count) cloud sessions"))
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
            if !usage.isComplete {
                // More sessions than one check reads: say the numbers are low rather than hide it.
                Text("Some older sessions aren't counted")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 1) {
                ForEach(usage.top(3, in: range)) { session in
                    Text("\(session.title) · \(AIUsageText.acus(session.acus))")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.top, 2)
        } else {
            Text("Asking Devin…")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 6)
        }
    }
}

/// Today · 7 days · 30 days.
private struct RangeSwitch: View {
    let center: UsageCenter

    var body: some View {
        HStack(spacing: 2) {
            ForEach(UsageRange.allCases) { range in
                RangeSegment(range: range, isSelected: center.range == range) { center.choose(range) }
            }
        }
        .padding(2)
        .background(.white.opacity(0.08), in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Range"))
    }
}

private struct RangeSegment: View {
    let range: UsageRange
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(range.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(isSelected ? 1 : isHovered ? 0.85 : 0.6))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 20)
                .background(.white.opacity(isSelected ? 0.18 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
