import GitHubCore
import NotchCore
import SwiftUI

extension GitHubModule {
    /// GitHub on Home: the count at small and medium, the top rows at large. It reads only what the center holds.
    public func homeWidget(_ kind: HomeWidgetKind, size: HomeWidgetSize, context: HomeWidgetContext) -> AnyView? {
        guard kind == .github else { return nil }
        return AnyView(GitHubWidget(module: self, size: size))
    }
}

struct GitHubWidget: View {
    let module: GitHubModule
    let size: HomeWidgetSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        }
    }

    private var small: some View {
        HomeSmallFace(caption: caption) {
            if let attention = module.center.attention {
                GitHubMark(mark: attention.mark, size: 15)
            } else {
                Image(systemName: module.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }
        } value: {
            Text(value)
                .font(.system(size: module.center.attention == nil ? 15 : 20, weight: .semibold))
                .contentTransition(.numericText(value: Double(module.center.attention?.count ?? 0)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibility))
    }

    private var medium: some View {
        HStack(spacing: 10) {
            Group {
                if let attention = module.center.attention {
                    GitHubMark(mark: attention.mark, size: 18)
                } else {
                    Image(systemName: module.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .frame(width: 30, height: 30)
            .background(.white.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(mediumTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Text(mediumCaption)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibility))
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeWidgetHeader(symbol: module.symbol, title: String(localized: "GitHub", comment: "Home widget name")) {
                if let attention = module.center.attention {
                    Text(attention.count, format: .number)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.55))
                        .accessibilityLabel(Text(GitHubText.spoken(attention)))
                }
            }
            if rows.isEmpty {
                HomeWidgetEmptyLine(emptyTitle)
            } else {
                let action = module.center.visiblePullRequests.first
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(rows.prefix(action == nil ? 4 : 3), id: \.id) { row in
                        HStack(spacing: 6) {
                            Text(row.title)
                                .font(.system(size: 11.5, weight: row.strong ? .semibold : .medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(row.detail)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white.opacity(row.strong ? 0.8 : 0.55))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(.white.opacity(row.strong ? 1 : 0.75))
                        .transition(.opacity)
                    }
                    if let action {
                        HStack {
                            Spacer(minLength: 0)
                            NotchPill(title: action.needsReview ? String(localized: "Review") : String(localized: "Open"), prominent: action.needsReview) {
                                module.open(action, review: action.needsReview)
                            }
                            .accessibilityHint(Text(action.needsReview ? "Opens the pull request's review page on GitHub." : "Opens the pull request on GitHub."))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: rows.map(\.id))
    }

    private struct Row {
        let id: String
        let title: String
        let detail: String
        let strong: Bool
    }

    private var rows: [Row] {
        let pulls = module.center.visiblePullRequests.prefix(3).map { request in
            Row(id: request.id, title: request.title, detail: detail(request), strong: request.needsAction)
        }
        let issues = module.center.visibleIssues.prefix(max(0, 4 - pulls.count)).map { issue in
            Row(id: issue.id, title: issue.title,
                detail: issue.reasons.contains(.mentioned)
                    ? String(localized: "Mentioned", comment: "GitHub widget row detail")
                    : String(localized: "Assigned", comment: "GitHub widget row detail"),
                strong: issue.reasons.contains(.mentioned))
        }
        return pulls + issues
    }

    private func detail(_ request: GitHubPullRequest) -> String {
        return switch request.progress {
        case .review: String(localized: "Review", comment: "GitHub widget row detail")
        case .fix: String(localized: "Fix", comment: "GitHub widget row detail")
        case .ready: String(localized: "Ready", comment: "GitHub widget row detail")
        case .waiting: String(localized: "Waiting", comment: "GitHub widget row detail")
        case .draft: String(localized: "Draft", comment: "GitHub widget row detail")
        case .merged: String(localized: "Merged", comment: "GitHub widget row detail")
        }
    }

    private var mediumTitle: String { rows.first?.title ?? value }
    private var mediumCaption: String { rows.first?.detail ?? caption }

    private var value: String {
        if let attention = module.center.attention {
            return attention.count > 9 ? "9+" : "\(attention.count)"
        }
        return emptyTitle
    }

    private var emptyTitle: String {
        switch module.center.connection {
        case .signedIn: String(localized: "All caught up", comment: "GitHub widget: nothing waiting")
        case .missingCLI, .signedOut, .connecting, .notChecked: String(localized: "Connect GitHub", comment: "GitHub widget: not signed in")
        case .unavailable: String(localized: "Offline", comment: "GitHub widget: GitHub cannot be reached")
        }
    }

    private var caption: String {
        if let attention = module.center.attention {
            switch attention.mark {
            case .review: String(localized: "to review", comment: "GitHub widget caption")
            case .failing: String(localized: "failing", comment: "GitHub widget caption")
            case .merged: String(localized: "merged", comment: "GitHub widget caption")
            }
        } else {
            module.title
        }
    }

    private var accessibility: String {
        if size == .medium, let row = rows.first { return "\(row.title), \(row.detail)" }
        if let attention = module.center.attention { return GitHubText.spoken(attention) }
        return emptyTitle
    }
}
