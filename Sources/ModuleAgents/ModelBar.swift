import AgentsCore
import NotchCore
import SwiftUI

/// Which models the tokens went to: one pill cut into a gray segment per model, biggest first and brightest.
/// A segment carries its model's name, or its share where the name doesn't fit; resting the pointer on any segment shows name and share.
struct ModelBar: View {
    let segments: [ModelUsage]
    let total: Int64
    /// Off-screen pictures: the segment whose tip shows, as if hovered.
    var snapshotTip: Int?
    @State private var hovered: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static let height: CGFloat = 22
    nonisolated static let gap: CGFloat = 2
    /// The narrowest a segment gets, however small its share.
    nonisolated static let minWidth: CGFloat = 6
    /// White opacities by rank. The last also serves "Other models".
    nonisolated static let shades: [Double] = [0.92, 0.7, 0.5, 0.32, 0.2]
    /// Extra room above and below that still counts as pointing at the bar.
    private static let hoverReach: CGFloat = 4

    init(totals: UsageTotals, snapshotTip: Int? = nil) {
        segments = Self.segments(totals.models)
        total = totals.tokens
        self.snapshotTip = snapshotTip
    }

    var body: some View {
        GeometryReader { proxy in
            let widths = Self.widths(segments, in: proxy.size.width)
            let shown = (hovered ?? snapshotTip).flatMap { segments.indices.contains($0) ? $0 : nil }
            HStack(spacing: Self.gap) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, model in
                    ViewThatFits(in: .horizontal) {
                        ForEach([model.name, AIUsageText.sharePercent(model, of: total)], id: \.self) { label in
                            Text(label)
                                .lineLimit(1)
                                .padding(.horizontal, 5)
                        }
                        Color.clear
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    // Black on the light grays, white on the dark ones.
                    .foregroundStyle(Self.shades[index] >= 0.5 ? .black : .white)
                    .frame(width: widths[index], height: Self.height)
                    .background(.white.opacity(Self.shades[index]), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .opacity(shown == nil || shown == index ? 1 : 0.55)
                    .transition(.opacity)
                }
            }
            .clipShape(Capsule())
            // One piece, so the notch's shadow isn't cast by each segment onto the next.
            .compositingGroup()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: segments)
            .padding(.vertical, Self.hoverReach)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): hovered = Self.segment(at: point.x, widths: widths)
                case .ended: hovered = nil
                }
            }
            .padding(.vertical, -Self.hoverReach)
            // Behind the bar, so the notch's shadow around the tip doesn't dim it.
            .background {
                // The clear layer spans the bar, so the tip's guide below is measured from the bar's left end.
                ZStack(alignment: .topLeading) {
                    Color.clear
                    if let shown {
                        let middle = widths[..<shown].reduce(0) { $0 + $1 + Self.gap } + widths[shown] / 2
                        NotchTip(text: Text(AIUsageText.share(segments[shown], of: total)), hasShadow: false)
                            .offset(y: Self.height + 6)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -3)))
                            // Centered under its segment, but kept within the bar's ends.
                            .alignmentGuide(.leading) { -max(0, min(middle - $0.width / 2, proxy.size.width - $0.width)) }
                    }
                }
                .frame(width: proxy.size.width, height: Self.height, alignment: .topLeading)
                .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.15), value: shown)
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Models used"))
        .accessibilityValue(Text(segments.map { AIUsageText.share($0, of: total) }.formatted(.list(type: .and))))
    }

    /// One segment per model; past the shades there are, the smallest become "Other models".
    nonisolated static func segments(_ models: [ModelUsage]) -> [ModelUsage] {
        let used = models.filter { $0.tokens > 0 }
        guard used.count > shades.count else { return used }
        let rest = used.dropFirst(shades.count - 1)
        let other = ModelUsage(name: String(localized: "Other models", comment: "AI Usage: the least used models, added together"),
                               tokens: rest.reduce(0) { $0 + $1.tokens }, cost: rest.reduce(0) { $0 + $1.cost })
        return used.prefix(shades.count - 1) + [other]
    }

    /// Widths that fill the bar with the gaps. A tiny share still gets a visible sliver, taken from the widest.
    nonisolated static func widths(_ segments: [ModelUsage], in width: CGFloat) -> [CGFloat] {
        let total = segments.reduce(0.0) { $0 + Double($1.tokens) }
        let room = max(0, width - gap * CGFloat(segments.count - 1))
        guard total > 0 else { return segments.map { _ in 0 } }
        var widths = segments.map { max(minWidth, room * CGFloat(Double($0.tokens) / total)) }
        if let widest = widths.indices.max(by: { widths[$0] < widths[$1] }) {
            widths[widest] = max(0, widths[widest] + room - widths.reduce(0, +))
        }
        return widths
    }

    /// The segment under `x`; a gap belongs to the segment before it.
    nonisolated static func segment(at x: CGFloat, widths: [CGFloat]) -> Int? {
        var end: CGFloat = 0
        for (index, width) in widths.enumerated() {
            end += width + gap
            if x < end { return index }
        }
        return widths.indices.last
    }
}
