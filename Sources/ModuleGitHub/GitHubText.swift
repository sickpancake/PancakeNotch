import Foundation
import GitHubCore

/// The words GitHub shows, kept apart from the views so they can be tested.
@MainActor
enum GitHubText {
    static func span(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let (value, units): (Int, Set<Duration.UnitsFormatStyle.Unit>) = switch total {
        case ..<60: (total, [.seconds])
        case ..<3_600: (total / 60 * 60, [.minutes])
        case ..<86_400: (total / 60 * 60, [.hours, .minutes])
        default: (total / 86_400 * 86_400, [.days])
        }
        return Duration.seconds(value).formatted(.units(allowed: units, width: .narrow))
    }

    static func summary(_ center: GitHubCenter) -> String? {
        if let problem = center.problem, !center.visiblePullRequests.isEmpty || !center.visibleIssues.isEmpty {
            let first = problem.components(separatedBy: .newlines).first ?? problem
            return first.count <= 34 ? first : String(first.prefix(33)) + "…"
        }
        if let attention = center.attention {
            switch attention.mark {
            case .review:
                return attention.reviews == 1
                    ? String(localized: "1 review", comment: "GitHub summary: one pull request waits for review")
                    : String(localized: "\(attention.reviews) reviews", comment: "GitHub summary: pull requests wait for review")
            case .failing:
                return attention.failing == 1
                    ? String(localized: "1 check failed", comment: "GitHub summary: one pull request has failing checks")
                    : String(localized: "\(attention.failing) checks failed", comment: "GitHub summary: pull requests have failing checks")
            case .merged:
                return attention.merged == 1
                    ? String(localized: "1 merged", comment: "GitHub summary: one pull request merged")
                    : String(localized: "\(attention.merged) merged", comment: "GitHub summary: pull requests merged")
            }
        }
        if center.connection == .signedOut || center.connection == .missingCLI {
            return String(localized: "Connect GitHub", comment: "GitHub module menu status while signed out")
        }
        if center.connection == .notChecked {
            return String(localized: "Checking GitHub…", comment: "GitHub module menu status while checking sign-in")
        }
        guard center.visiblePullRequests.isEmpty && center.visibleIssues.isEmpty else { return nil }
        return center.pullRequests.isEmpty && center.issues.isEmpty
            ? String(localized: "All caught up", comment: "GitHub module menu status with nothing waiting")
            : String(localized: "Nothing to show", comment: "GitHub module menu status when filters hide every row")
    }

    static func spoken(_ attention: GitHubAttention) -> String {
        switch attention.mark {
        case .review:
            return attention.count == 1
                ? String(localized: "A pull request needs your review", comment: "VoiceOver, compact GitHub ear")
                : String(localized: "\(attention.count) pull requests need your review", comment: "VoiceOver, compact GitHub ear")
        case .failing:
            return attention.count == 1
                ? String(localized: "A pull request has failing checks", comment: "VoiceOver, compact GitHub ear")
                : String(localized: "\(attention.count) pull requests have failing checks", comment: "VoiceOver, compact GitHub ear")
        case .merged:
            return attention.count == 1
                ? String(localized: "A pull request merged", comment: "VoiceOver, compact GitHub ear")
                : String(localized: "\(attention.count) pull requests merged", comment: "VoiceOver, compact GitHub ear")
        }
    }

    static func pullRequestLine(_ request: GitHubPullRequest, now: Date = .now) -> String {
        let time = span(now.timeIntervalSince(request.updatedAt))
        let state: String
        if request.needsReview {
            state = String(localized: "Review requested", comment: "GitHub row status")
        } else if request.state == .merged {
            state = String(localized: "Merged", comment: "GitHub row status")
        } else if request.isDraft {
            state = String(localized: "Draft", comment: "GitHub row status")
        } else {
            var parts: [String] = []
            switch request.review {
            case .changesRequested: parts.append(String(localized: "Changes requested", comment: "GitHub row review state"))
            case .approved: parts.append(String(localized: "Approved", comment: "GitHub row review state"))
            case .required: parts.append(String(localized: "Review required", comment: "GitHub row review state"))
            case .none: break
            }
            let checks = switch request.checks {
            case .failed: String(localized: "Checks failed", comment: "GitHub row status")
            case .running: String(localized: "Checks running", comment: "GitHub row status")
            case .passed: String(localized: "Checks passed", comment: "GitHub row status")
            case .unknown: String(localized: "No checks", comment: "GitHub row status")
            }
            parts.append(checks)
            state = parts.joined(separator: " · ")
        }
        return String(localized: "\(request.author) · \(state) · \(time) ago", comment: "GitHub row author, status and age")
    }

    static func issueLine(_ issue: GitHubIssue, now: Date = .now) -> String {
        let time = span(now.timeIntervalSince(issue.updatedAt))
        var parts: [String] = []
        if issue.reasons.contains(.assigned) { parts.append(String(localized: "Assigned", comment: "GitHub issue row status")) }
        if issue.reasons.contains(.mentioned) { parts.append(String(localized: "Mentioned", comment: "GitHub issue row status")) }
        let reason = parts.joined(separator: " · ")
        return String(localized: "\(issue.author) · \(reason) · \(time) ago", comment: "GitHub issue row author, status and age")
    }

    static func peek(_ alert: GitHubAlert) -> (subject: String, verb: String) {
        let verb = switch alert.kind {
        case .reviewRequested: String(localized: "needs your review", comment: "GitHub peek, after the pull request title")
        case .checksFailed: String(localized: "has failing checks", comment: "GitHub peek, after the pull request title")
        case .merged: String(localized: "merged", comment: "GitHub peek, after the pull request title")
        case .mentioned: String(localized: "mentioned you", comment: "GitHub peek, after the issue title")
        }
        return (alert.title, verb)
    }
}
