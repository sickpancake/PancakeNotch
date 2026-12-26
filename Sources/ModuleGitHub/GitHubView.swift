import GitHubCore
import NotchCore
import SwiftUI

/// The open GitHub panel: pull requests and issues behind one small capsule switch, each row opening on GitHub.
struct GitHubView: View {
    let module: GitHubModule
    let layout: GitHubLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let center = module.center
        VStack(spacing: 0) {
            band
                .frame(height: layout.bandHeight)
                .padding(.horizontal, GitHubLayout.sidePadding)
            content(center)
        }
        .frame(width: layout.body.width, height: layout.body.height, alignment: .top)
        .foregroundStyle(.white)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: module.page)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: center.connection)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: center.visiblePullRequests.isEmpty)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: center.visibleIssues.isEmpty)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: center.problem)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("GitHub"))
    }

    private var band: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Color.clear.frame(width: layout.notchWidth)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    PageSwitch(module: module)
                    PageSwitch(module: module, inset: 6)
                    PageSwitch(module: module, compact: true)
                }
            }
            .notchBandRightSide(width: layout.bandSideWidth)
        }
    }

    @ViewBuilder
    private func content(_ center: GitHubCenter) -> some View {
        if showsConnect(center) {
            ConnectState(center: center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, GitHubLayout.bottomPadding)
                .transition(.opacity)
        } else if module.page == .pullRequests {
            if center.visiblePullRequests.isEmpty {
                EmptyState(symbol: center.pullRequests.isEmpty ? "checkmark" : "line.3.horizontal.decrease.circle",
                           title: center.pullRequests.isEmpty ? "All caught up" : "Nothing to show",
                           detail: center.pullRequests.isEmpty ? "No pull requests are waiting on you." : "Nothing here matches your GitHub filters.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, GitHubLayout.bottomPadding)
                    .transition(.opacity)
            } else {
                PullRequestList(module: module)
                    .transition(.opacity)
            }
        } else {
            if center.visibleIssues.isEmpty {
                EmptyState(symbol: center.issues.isEmpty ? "checkmark" : "line.3.horizontal.decrease.circle",
                           title: center.issues.isEmpty ? "All caught up" : "Nothing to show",
                           detail: center.issues.isEmpty ? "No assigned or mentioned issues are waiting on you." : "Nothing here matches your GitHub filters.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, GitHubLayout.bottomPadding)
                    .transition(.opacity)
            } else {
                IssueList(module: module)
                    .transition(.opacity)
            }
        }
    }

    private func showsConnect(_ center: GitHubCenter) -> Bool {
        if !center.pullRequests.isEmpty || !center.issues.isEmpty { return false }
        return switch center.connection {
        case .signedIn: false
        case .notChecked, .missingCLI, .signedOut, .connecting, .unavailable: true
        }
    }
}

/// Pull requests · Issues, in the same capsule style as Timer's mode switch.
private struct PageSwitch: View {
    let module: GitHubModule
    var compact = false
    var inset: CGFloat = 10

    var body: some View {
        HStack(spacing: 2) {
            segment(.pullRequests, title: String(localized: "Pull requests", comment: "GitHub page switch"), count: module.center.visiblePullRequests.count, symbol: compact ? "arrow.triangle.pull" : nil)
            segment(.issues, title: String(localized: "Issues", comment: "GitHub page switch"), count: module.center.visibleIssues.count, symbol: compact ? "number.circle" : nil)
        }
        .padding(2)
        .background(.white.opacity(0.08), in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("GitHub list"))
    }

    private func segment(_ page: GitHubPage, title: String, count: Int, symbol: String?) -> some View {
        PageSegment(title: title, count: count, symbol: symbol, inset: inset, isSelected: module.page == page) {
            module.showPage(page)
        }
    }
}

private struct PageSegment: View {
    let title: String
    let count: Int
    /// Shown instead of the words when the module tab needs the band's room.
    var symbol: String?
    let inset: CGFloat
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) } else { Text(title).lineLimit(1) }
                Text(count, format: .number)
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(isSelected ? 0.7 : 0.45))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(isSelected ? 1 : isHovered ? 0.85 : 0.6))
            .padding(.horizontal, inset)
            .frame(height: 20)
            .background(.white.opacity(isSelected ? 0.18 : 0), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isSelected)
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .help(symbol == nil ? Text(verbatim: "") : Text(title))
        .accessibilityLabel(Text("\(title), \(count)"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ConnectState: View {
    let center: GitHubCenter

    var body: some View {
        VStack(spacing: 10) {
            switch center.connection {
            case .missingCLI:
                PanelNote(symbol: "terminal", title: "Install the GitHub CLI",
                          detail: "PancakeNotch reads GitHub through gh, so your token stays in the CLI's sign-in.")
            case .connecting:
                PanelNote(symbol: "person.crop.circle.badge.clock", title: "Finish signing in",
                          detail: "GitHub's device sign-in is open in your browser. Paste the copied code if it asks.")
                NotchPill(title: String(localized: "Cancel", comment: "Cancel GitHub device sign-in")) {
                    center.cancelConnect()
                }
                .accessibilityHint(Text("Stops the waiting GitHub sign-in."))
            case .unavailable:
                PanelNote(symbol: "wifi.exclamationmark", title: "GitHub couldn't be reached",
                          detail: "Check your connection, then try again.")
                NotchPill(title: String(localized: "Try Again"), prominent: true) {
                    center.refresh()
                }
            case .notChecked:
                PanelNote(symbol: "ellipsis.circle", title: "Checking GitHub",
                          detail: "Looking for the GitHub CLI's sign-in.")
            case .signedOut, .signedIn:
                PanelNote(symbol: "person.crop.circle", title: "Connect GitHub",
                          detail: "Uses the GitHub CLI's sign-in and copies the one-time code. Nothing is written to GitHub unless you click Re-run.")
                HStack(spacing: 8) {
                    NotchPill(title: String(localized: "Use GitHub CLI", comment: "Check the GitHub CLI's existing sign-in")) {
                        center.refresh()
                    }
                    .accessibilityHint(Text("Checks whether the GitHub CLI is already signed in."))
                    NotchPill(title: String(localized: "Connect"), symbol: "person.crop.circle", prominent: true) {
                        center.connect()
                    }
                    .accessibilityHint(Text("Starts GitHub's device sign-in in your browser."))
                }
            }
            if let problem = center.problem, center.connection != .missingCLI {
                Text(problem)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
    }
}

private struct EmptyState: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        PanelNote(symbol: symbol, title: title, detail: detail)
    }
}

/// A failed refresh or Re-run, inline like AI Usage's hub errors.
private struct ListProblem: View {
    let problem: String

    var body: some View {
        Text(problem)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.65))
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, GitHubRow.inset)
            .padding(.vertical, 6)
            .transition(.opacity)
    }
}

private struct PullRequestList: View {
    let module: GitHubModule
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PanelScroll(isSnapshot: module.isSnapshot, bottomMargin: GitHubLayout.bottomPadding) {
            VStack(spacing: 0) {
                if let problem = module.center.problem { ListProblem(problem: problem) }
                ForEach(module.center.visiblePullRequests) { request in
                    PullRequestRow(module: module, request: request)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, GitHubLayout.sidePadding - GitHubRow.inset)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: module.center.visiblePullRequests.map(\.id))
        }
    }
}

private struct IssueList: View {
    let module: GitHubModule
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PanelScroll(isSnapshot: module.isSnapshot, bottomMargin: GitHubLayout.bottomPadding) {
            VStack(spacing: 0) {
                if let problem = module.center.problem { ListProblem(problem: problem) }
                ForEach(module.center.visibleIssues) { issue in
                    IssueRow(module: module, issue: issue)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, GitHubLayout.sidePadding - GitHubRow.inset)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: module.center.visibleIssues.map(\.id))
        }
    }
}

private enum GitHubRow {
    static let inset: CGFloat = 10
}

private struct PullRequestRow: View {
    let module: GitHubModule
    let request: GitHubPullRequest
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            RowMark(request: request)
            VStack(alignment: .leading, spacing: 2) {
                Text(request.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(request.isQuiet ? 0.62 : 1))
                    .lineLimit(1)
                Text("\(request.repo) #\(request.number) · \(GitHubText.pullRequestLine(request))")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(request.isQuiet ? 0.42 : 0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if request.state == .open, !request.isDraft, !request.needsReview, request.checks == .failed {
                let isRerunning = module.center.rerunning.contains(request.id)
                NotchPill(title: isRerunning ? String(localized: "Re-running…", comment: "GitHub checks are being rerun") : String(localized: "Re-run", comment: "Rerun failed GitHub checks")) {
                    module.rerun(request)
                }
                .disabled(isRerunning)
                .opacity(isRerunning ? 0.45 : 1)
                .accessibilityHint(Text("Reruns the failed GitHub Actions jobs."))
            }
            NotchPill(title: request.needsReview && request.state == .open ? String(localized: "Review") : String(localized: "Open")) {
                module.open(request, review: request.needsReview && request.state == .open)
            }
            .accessibilityHint(Text(request.needsReview && request.state == .open ? "Opens the pull request's review page on GitHub." : "Opens the pull request on GitHub."))
        }
        .padding(.horizontal, GitHubRow.inset)
        .frame(height: 40)
        .background(.white.opacity(isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityElement(children: .contain)
    }
}

private struct RowMark: View {
    let request: GitHubPullRequest

    var body: some View {
        Group {
            switch request.progress {
            case .review:
                Image(systemName: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, StatusColors.orange)
            case .fix:
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, StatusColors.red)
            case .ready:
                Image(systemName: "arrow.triangle.merge").foregroundStyle(StatusColors.orange)
            case .waiting:
                Image(systemName: "clock.circle").foregroundStyle(StatusColors.blue)
            case .draft:
                Image(systemName: "circle").foregroundStyle(.white.opacity(0.4))
            case .merged:
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, StatusColors.green)
            }
        }
        .font(.system(size: 17, weight: .regular))
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

private struct IssueRow: View {
    let module: GitHubModule
    let issue: GitHubIssue
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "number.circle")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(issue.reasons.contains(.assigned) ? StatusColors.orange : issue.reasons.contains(.mentioned) ? StatusColors.blue : .white.opacity(0.55))
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text("\(issue.repo) #\(issue.number) · \(GitHubText.issueLine(issue))")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ForEach(issue.labels.prefix(2), id: \.self) { label in
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(.white.opacity(0.08), in: Capsule())
                    .lineLimit(1)
            }
            NotchPill(title: String(localized: "Open")) {
                module.open(issue)
            }
        }
        .padding(.horizontal, GitHubRow.inset)
        .frame(height: 40)
        .background(.white.opacity(isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityElement(children: .contain)
    }
}
