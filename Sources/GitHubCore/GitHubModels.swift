import Foundation

public enum GitHubConnection: Equatable, Sendable {
    case notChecked
    case missingCLI
    case signedOut
    case connecting
    case unavailable
    case signedIn(String)
}

public enum GitHubPullState: Equatable, Sendable {
    case open
    case merged
}

public enum GitHubCheckState: Equatable, Sendable {
    case unknown
    case running
    case passed
    case failed
}

public enum GitHubReviewState: Equatable, Sendable {
    case none
    case required
    case approved
    case changesRequested
}

public enum GitHubPullRequestProgress: Equatable, Sendable {
    case review
    case fix
    case ready
    case waiting
    case draft
    case merged
}

public struct GitHubPullRequest: Equatable, Identifiable, Sendable {
    public let id: String
    public let number: Int
    public let title: String
    public let repo: String
    public let author: String
    public let url: URL
    public let isDraft: Bool
    public let state: GitHubPullState
    public let review: GitHubReviewState
    public let checks: GitHubCheckState
    public let updatedAt: Date
    /// GitHub is waiting for you to review it.
    public let needsReview: Bool

    public init(id: String, number: Int, title: String, repo: String, author: String, url: URL, isDraft: Bool,
                state: GitHubPullState, review: GitHubReviewState, checks: GitHubCheckState, updatedAt: Date, needsReview: Bool) {
        self.id = id
        self.number = number
        self.title = title
        self.repo = repo
        self.author = author
        self.url = url
        self.isDraft = isDraft
        self.state = state
        self.review = review
        self.checks = checks
        self.updatedAt = updatedAt
        self.needsReview = needsReview
    }

    /// Merged and draft rows stay quiet in the list.
    public var isQuiet: Bool { state == .merged || isDraft }

    /// What the row means at a glance, independent of which search found it.
    public var progress: GitHubPullRequestProgress {
        if state == .merged { return .merged }
        if needsReview { return .review }
        if isDraft { return .draft }
        if review == .changesRequested || checks == .failed { return .fix }
        if review == .required || checks == .running || checks == .unknown { return .waiting }
        return .ready
    }

    /// Review it, fix it, or merge it: the work the default filter keeps.
    public var needsAction: Bool {
        progress == .review || progress == .fix || progress == .ready
    }
}

public enum GitHubPullRequestFilter: String, CaseIterable, Equatable, Hashable, Sendable {
    case needsAction
    case open
    case everything

    func includes(_ request: GitHubPullRequest) -> Bool {
        switch self {
        case .needsAction: return request.needsAction
        case .open: return request.state == .open
        case .everything: return true
        }
    }
}

public enum GitHubIssueReason: String, Equatable, Hashable, Sendable {
    case assigned
    case mentioned
}

public enum GitHubIssueFilter: String, CaseIterable, Equatable, Hashable, Sendable {
    case assignedAndMentioned
    case assigned
    case mentioned

    func includes(_ issue: GitHubIssue) -> Bool {
        switch self {
        case .assignedAndMentioned: return true
        case .assigned: return issue.reasons.contains(.assigned)
        case .mentioned: return issue.reasons.contains(.mentioned)
        }
    }
}

public struct GitHubIssue: Equatable, Identifiable, Sendable {
    public let id: String
    public let number: Int
    public let title: String
    public let repo: String
    public let author: String
    public let url: URL
    public let labels: [String]
    public let reasons: Set<GitHubIssueReason>
    public let updatedAt: Date

    public init(id: String, number: Int, title: String, repo: String, author: String, url: URL,
                labels: [String], reasons: Set<GitHubIssueReason>, updatedAt: Date) {
        self.id = id
        self.number = number
        self.title = title
        self.repo = repo
        self.author = author
        self.url = url
        self.labels = labels
        self.reasons = reasons
        self.updatedAt = updatedAt
    }
}

public enum GitHubAlertKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case reviewRequested
    case checksFailed
    case merged
    case mentioned
}

public struct GitHubAlert: Equatable, Sendable {
    public let kind: GitHubAlertKind
    public let title: String
    public let repo: String
    public let number: Int
    public let url: URL

    public init(kind: GitHubAlertKind, title: String, repo: String, number: Int, url: URL) {
        self.kind = kind
        self.title = title
        self.repo = repo
        self.number = number
        self.url = url
    }
}

public enum GitHubAttentionMark: Equatable, Sendable {
    case review
    case failing
    case merged
}

public struct GitHubAttention: Equatable, Sendable {
    public let mark: GitHubAttentionMark
    public let count: Int
    public let reviews: Int
    public let failing: Int
    public let merged: Int

    public init(mark: GitHubAttentionMark, count: Int, reviews: Int, failing: Int, merged: Int) {
        self.mark = mark
        self.count = count
        self.reviews = reviews
        self.failing = failing
        self.merged = merged
    }
}

public extension Array where Element == GitHubPullRequest {
    /// The one compact state issue #98 shows: reviews first, then failed checks, then a recent merge.
    func attention(recentlyMergedWithin window: TimeInterval = 24 * 3600, now: Date = .now) -> GitHubAttention? {
        let reviews = filter { $0.needsReview && $0.state == .open }
        let failing = filter { !$0.needsReview && !$0.isDraft && $0.state == .open && $0.checks == .failed }
        let merged = filter { $0.state == .merged && now.timeIntervalSince($0.updatedAt) <= window }
        if !reviews.isEmpty {
            return GitHubAttention(mark: .review, count: Set(reviews.map(\.id)).count, reviews: reviews.count, failing: failing.count, merged: merged.count)
        }
        if !failing.isEmpty {
            return GitHubAttention(mark: .failing, count: Set(failing.map(\.id)).count, reviews: reviews.count, failing: failing.count, merged: merged.count)
        }
        if !merged.isEmpty {
            return GitHubAttention(mark: .merged, count: Set(merged.map(\.id)).count, reviews: reviews.count, failing: failing.count, merged: merged.count)
        }
        return nil
    }
}
