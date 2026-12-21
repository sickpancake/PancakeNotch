import GitHubCore
import NotchCore
import SwiftUI

/// The one small colored mark GitHub uses: orange for reviews, red for failing checks, green for a merge.
struct GitHubMark: View {
    let mark: GitHubAttentionMark
    let size: CGFloat

    var body: some View {
        Group {
            switch mark {
            case .review:
                Image(systemName: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, StatusColors.orange)
            case .failing:
                Image(systemName: "xmark.circle").foregroundStyle(StatusColors.red)
            case .merged:
                Image(systemName: "checkmark.circle").foregroundStyle(StatusColors.green)
            }
        }
        .font(.system(size: size * 0.92, weight: .regular))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The compact ear: the most urgent mark and the number behind it.
struct GitHubEar: View {
    let module: GitHubModule

    var body: some View {
        if let attention = module.center.attention {
            HStack(spacing: 2) {
                GitHubMark(mark: attention.mark, size: 13)
                Text(attention.count > 9 ? "9+" : "\(attention.count)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(GitHubText.spoken(attention)))
        } else {
            Image(systemName: module.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .accessibilityHidden(true)
        }
    }
}

/// The strip under the compact notch for a review request, failed checks, a merge or a mention.
struct GitHubPeek: View {
    let alert: GitHubAlert

    var body: some View {
        let text = GitHubText.peek(alert)
        HStack(spacing: 6) {
            Image(systemName: alert.kind == .mentioned ? "at" : "arrow.triangle.pull")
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
            Text("\(alert.repo) #\(alert.number)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .truncationMode(.tail)
                .layoutPriority(-1)
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([text.subject, text.verb, "\(alert.repo) #\(alert.number)"].joined(separator: " ")))
    }
}
