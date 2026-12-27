import GitHubCore
import SwiftUI

/// GitHub on the Modules page: a practice notch with made-up pull requests, and what it does with its switch.
struct GitHubModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void

    private let points = [
        String(localized: "Reviews requested from you and your own pull requests, with checks and review state"),
        String(localized: "Assigned and mentioned issues, with their labels"),
        String(localized: "An orange, red or green status mark and count beside the notch"),
        String(localized: "Uses the GitHub CLI's sign-in: PancakeNotch never sees a token"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "github",
            practice: .github,
            summary: String(localized: "Try a few sample pull requests and issues here or in Learn. Your real GitHub is only read while this module is on."),
            points: points,
            inactiveHint: String(localized: "Turn on GitHub to try it here."),
            activeHint: String(localized: "These pull requests are pretend. Hover the notch and switch to Issues."),
            learnHint: String(localized: "Opens a hands-on GitHub lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            GitHubSettingsRows(settings: context.githubSettings, center: context.github)
        }
    }
}

/// GitHub's settings: the CLI account, the compact count, and when a strip pops up.
struct GitHubSettingsRows: View {
    @Bindable var settings: GitHubSettings
    let center: GitHubCenter

    var body: some View {
        HairlineRows {
            SettingsRow(
                title: String(localized: "GitHub account"),
                subtitle: accountSubtitle
            ) {
                accountControl
            }
            .searchTarget("github.account")
            SettingsRow(
                title: String(localized: "Show pull requests"),
                subtitle: String(localized: "Needs action means a review is waiting, checks or changes need fixing, or checks pass with no review still required.")
            ) {
                MonochromeDropdown(
                    title: String(localized: "Show pull requests"),
                    sections: [GitHubPullRequestFilter.allCases.map { DropdownOption(value: $0, label: $0.label) }],
                    selection: $settings.pullRequestFilter
                )
            }
            .searchTarget("github.pullRequests")
            SettingsRow(
                title: String(localized: "Show issues"),
                subtitle: String(localized: "Assigned issues are yours to finish; mentions are threads you were pulled into.")
            ) {
                MonochromeDropdown(
                    title: String(localized: "Show issues"),
                    sections: [GitHubIssueFilter.allCases.map { DropdownOption(value: $0, label: $0.label) }],
                    selection: $settings.issueFilter
                )
            }
            .searchTarget("github.issues")
            SettingsRow(
                title: String(localized: "Show a count beside the notch"),
                subtitle: String(localized: "An orange ! means someone needs your review. A red × means checks failed. Choose Everything to also see recent merges (green ✓).")
            ) {
                Toggle(String(localized: "Show a count beside the notch"), isOn: $settings.showEarCount)
                    .labelsHidden()
            }
            .searchTarget("github.count")
            SettingsRow(
                title: String(localized: "Tell me when"),
                subtitle: String(localized: "A short strip slides out under the notch. Nothing is written to GitHub.")
            ) {
                MonochromeChips(
                    title: String(localized: "Tell me when"),
                    options: GitHubAlertKind.allCases.map { ($0, $0.label) },
                    selection: alertSelection
                )
            }
            .searchTarget("github.alerts")
        }
        .onAppear { center.refresh() }
    }

    private var accountSubtitle: String {
        switch center.connection {
        case .signedIn(let login):
            String(localized: "Signed in through the GitHub CLI as \(login).", comment: "GitHub settings account row")
        case .connecting:
            center.problem ?? String(localized: "Finish GitHub's device sign-in in your browser. Paste the copied code if it asks.", comment: "GitHub settings account row")
        case .missingCLI:
            String(localized: "Install the GitHub CLI (gh), then connect. PancakeNotch never sees a token.", comment: "GitHub settings account row")
        case .notChecked:
            String(localized: "Checking the GitHub CLI's sign-in…", comment: "GitHub settings account row")
        case .signedOut:
            center.problem ?? String(localized: "Uses the GitHub CLI's sign-in and copies the one-time code. Nothing is written to GitHub unless you click Re-run.", comment: "GitHub settings account row")
        case .unavailable:
            center.problem ?? String(localized: "GitHub couldn't be reached.", comment: "GitHub settings account row")
        }
    }

    @ViewBuilder
    private var accountControl: some View {
        switch center.connection {
        case .signedIn:
            Image(systemName: "checkmark.circle.fill")
                .font(.app(size: 15, weight: .medium))
                .foregroundStyle(AppPalette.secondaryText)
                .accessibilityLabel(Text("Signed in"))
        case .connecting:
            HStack(spacing: 8) {
                Text(String(localized: "Signing in…", comment: "GitHub settings while device sign-in runs"))
                    .font(.app(size: 12.5, weight: .medium))
                    .foregroundStyle(AppPalette.secondaryText)
                Button(String(localized: "Cancel", comment: "Cancel GitHub device sign-in")) {
                    center.cancelConnect()
                }
                .accessibilityHint(Text("Stops the waiting GitHub sign-in."))
            }
        case .notChecked:
            Text(String(localized: "Checking…", comment: "GitHub settings while its sign-in is checked"))
                .font(.app(size: 12.5, weight: .medium))
                .foregroundStyle(AppPalette.secondaryText)
        case .missingCLI, .signedOut, .unavailable:
            Button(String(localized: "Connect")) {
                center.connect()
            }
            .disabled(center.connection == .missingCLI)
            .accessibilityHint(Text("Starts GitHub's device sign-in in your browser."))
        }
    }

    private var alertSelection: Binding<Set<GitHubAlertKind>> {
        Binding {
            Set(GitHubAlertKind.allCases.filter { kind in
                switch kind {
                case .reviewRequested: settings.peekReviewRequested
                case .checksFailed: settings.peekChecksFailed
                case .merged: settings.peekMerged
                case .mentioned: settings.peekMentioned
                }
            })
        } set: { selected in
            settings.peekReviewRequested = selected.contains(.reviewRequested)
            settings.peekChecksFailed = selected.contains(.checksFailed)
            settings.peekMerged = selected.contains(.merged)
            settings.peekMentioned = selected.contains(.mentioned)
        }
    }
}

private extension GitHubAlertKind {
    var label: String {
        switch self {
        case .reviewRequested: String(localized: "Review requested", comment: "GitHub alert setting")
        case .checksFailed: String(localized: "Checks fail", comment: "GitHub alert setting")
        case .merged: String(localized: "Merged", comment: "GitHub alert setting")
        case .mentioned: String(localized: "Mentioned", comment: "GitHub alert setting")
        }
    }
}

private extension GitHubPullRequestFilter {
    var label: String {
        switch self {
        case .needsAction: String(localized: "Needs action", comment: "GitHub pull request filter")
        case .open: String(localized: "All open", comment: "GitHub pull request filter")
        case .everything: String(localized: "Everything", comment: "GitHub pull request filter")
        }
    }
}

private extension GitHubIssueFilter {
    var label: String {
        switch self {
        case .assignedAndMentioned: String(localized: "All issues", comment: "GitHub issue filter")
        case .assigned: String(localized: "Assigned", comment: "GitHub issue filter")
        case .mentioned: String(localized: "Mentions", comment: "GitHub issue filter")
        }
    }
}
