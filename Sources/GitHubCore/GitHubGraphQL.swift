import Foundation

/// One GraphQL round trip through `gh`: review requests, your pull requests, recent merges, and issues.
public enum GitHubGraphQL {
    public struct Payload: Equatable, Sendable {
        public let login: String
        public let pullRequests: [GitHubPullRequest]
        public let issues: [GitHubIssue]
    }

    public struct DecodeError: Error, Equatable {
        public let message: String
    }

    public static let query = """
    query GitHubNotch {
      viewer { login }
      reviewRequested: search(type: ISSUE, first: 20, query: "is:pr is:open review-requested:@me") {
        nodes { ... on PullRequest { ...NotchPullRequest } }
      }
      authored: search(type: ISSUE, first: 20, query: "is:pr is:open author:@me") {
        nodes { ... on PullRequest { ...NotchPullRequest } }
      }
      merged: search(type: ISSUE, first: 5, query: "is:pr is:merged author:@me sort:updated-desc") {
        nodes { ... on PullRequest { ...NotchPullRequest } }
      }
      assigned: search(type: ISSUE, first: 20, query: "is:issue is:open assignee:@me") {
        nodes { ... on Issue { ...NotchIssue } }
      }
      mentioned: search(type: ISSUE, first: 20, query: "is:issue is:open mentions:@me") {
        nodes { ... on Issue { ...NotchIssue } }
      }
    }

    fragment NotchPullRequest on PullRequest {
      id
      number
      title
      url
      updatedAt
      isDraft
      state
      reviewDecision
      author { login }
      repository { nameWithOwner }
      commits(last: 1) {
        nodes { commit { statusCheckRollup { state } } }
      }
    }

    fragment NotchIssue on Issue {
      id
      number
      title
      url
      updatedAt
      state
      author { login }
      repository { nameWithOwner }
      labels(first: 8) { nodes { name } }
    }
    """

    public static func payload(from data: Data, now: Date = .now) throws -> Payload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: .iso8601) { return date }
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date: \(text)")
        }
        guard let result = try? decoder.decode(Result.self, from: data), let login = result.data.viewer?.login else {
            throw DecodeError(message: String(localized: "GitHub didn't answer in the shape PancakeNotch expected.", comment: "GitHub data decoding failed"))
        }

        var pullRequests: [String: GitHubPullRequest] = [:]
        for node in result.data.reviewRequested?.nodes ?? [] { addPullRequest(node, needsReview: true, into: &pullRequests, now: now) }
        for node in result.data.authored?.nodes ?? [] { addPullRequest(node, needsReview: false, into: &pullRequests, now: now) }
        for node in result.data.merged?.nodes ?? [] { addPullRequest(node, needsReview: false, into: &pullRequests, now: now) }

        var issues: [String: GitHubIssue] = [:]
        for node in result.data.assigned?.nodes ?? [] { addIssue(node, reason: .assigned, into: &issues) }
        for node in result.data.mentioned?.nodes ?? [] { addIssue(node, reason: .mentioned, into: &issues) }

        return Payload(login: login,
                       pullRequests: pullRequests.values.sorted(by: pullRequestOrder),
                       issues: issues.values.sorted { $0.updatedAt > $1.updatedAt })
    }

    private static func addPullRequest(_ node: Node?, needsReview: Bool, into all: inout [String: GitHubPullRequest], now: Date) {
        guard let node, let request = node.pullRequest else { return }
        if request.state == .merged, now.timeIntervalSince(request.updatedAt) > 24 * 3600 { return }
        if let old = all[request.id] {
            all[request.id] = GitHubPullRequest(id: old.id, number: old.number, title: old.title, repo: old.repo, author: old.author,
                                                url: old.url, isDraft: old.isDraft, state: old.state, review: old.review,
                                                checks: old.checks, updatedAt: max(old.updatedAt, request.updatedAt),
                                                needsReview: old.needsReview || needsReview)
        } else {
            all[request.id] = GitHubPullRequest(id: request.id, number: request.number, title: request.title, repo: request.repo,
                                                author: request.author, url: request.url, isDraft: request.isDraft, state: request.state,
                                                review: request.review, checks: request.checks, updatedAt: request.updatedAt,
                                                needsReview: needsReview)
        }
    }

    private static func addIssue(_ node: Node?, reason: GitHubIssueReason, into all: inout [String: GitHubIssue]) {
        guard let node, let issue = node.issue else { return }
        if let old = all[issue.id] {
            all[issue.id] = GitHubIssue(id: old.id, number: old.number, title: old.title, repo: old.repo, author: old.author,
                                        url: old.url, labels: old.labels, reasons: old.reasons.union([reason]), updatedAt: max(old.updatedAt, issue.updatedAt))
        } else {
            all[issue.id] = GitHubIssue(id: issue.id, number: issue.number, title: issue.title, repo: issue.repo,
                                        author: issue.author, url: issue.url, labels: issue.labels,
                                        reasons: [reason], updatedAt: issue.updatedAt)
        }
    }

    private static func pullRequestOrder(_ left: GitHubPullRequest, _ right: GitHubPullRequest) -> Bool {
        func rank(_ request: GitHubPullRequest) -> Int {
            if request.needsReview { return 0 }
            if request.state == .open && !request.isDraft && request.checks == .failed { return 1 }
            if request.state == .open && !request.isDraft { return 2 }
            if request.state == .open { return 3 }
            return 4
        }
        if rank(left) != rank(right) { return rank(left) < rank(right) }
        return left.updatedAt > right.updatedAt
    }
}

private extension GitHubGraphQL {
    struct Result: Decodable { var data: DataPayload }
    struct DataPayload: Decodable {
        var viewer: Viewer?
        var reviewRequested: Search?
        var authored: Search?
        var merged: Search?
        var assigned: Search?
        var mentioned: Search?
    }
    struct Viewer: Decodable { var login: String }
    struct Search: Decodable { var nodes: [Node?]? }
    struct Node: Decodable {
        var id: String?
        var number: Int?
        var title: String?
        var url: URL?
        var updatedAt: Date?
        var isDraft: Bool?
        var state: String?
        var reviewDecision: String?
        var author: Actor?
        var repository: Repository?
        var commits: Commits?
        var labels: Labels?

        var pullRequest: GitHubPullRequest? {
            guard isDraft != nil, let id, let number, let title, let url, let updatedAt, let repository else { return nil }
            return GitHubPullRequest(id: id, number: number, title: title, repo: repository.nameWithOwner,
                                     author: author?.login ?? "ghost", url: url, isDraft: isDraft ?? false,
                                     state: state == "MERGED" ? .merged : .open,
                                     review: reviewState(reviewDecision), checks: commits?.checkState ?? .unknown,
                                     updatedAt: updatedAt, needsReview: false)
        }

        var issue: GitHubIssue? {
            guard let id, let number, let title, let url, let updatedAt, let repository else { return nil }
            return GitHubIssue(id: id, number: number, title: title, repo: repository.nameWithOwner,
                               author: author?.login ?? "ghost", url: url, labels: labels?.names ?? [],
                               reasons: [], updatedAt: updatedAt)
        }

        func reviewState(_ value: String?) -> GitHubReviewState {
            switch value {
            case "APPROVED": .approved
            case "CHANGES_REQUESTED": .changesRequested
            case "REVIEW_REQUIRED": .required
            default: .none
            }
        }
    }
    struct Actor: Decodable { var login: String }
    struct Repository: Decodable { var nameWithOwner: String }
    struct Commits: Decodable {
        var nodes: [CommitNode?]?
        var checkState: GitHubCheckState {
            guard let state = nodes?.first??.commit.statusCheckRollup?.state else { return .unknown }
            switch state {
            case "SUCCESS": return .passed
            case "FAILURE", "ERROR": return .failed
            case "PENDING", "EXPECTED": return .running
            default: return .unknown
            }
        }
    }
    struct CommitNode: Decodable { var commit: Commit }
    struct Commit: Decodable { var statusCheckRollup: StatusCheckRollup? }
    struct StatusCheckRollup: Decodable { var state: String }
    struct Labels: Decodable {
        var nodes: [Label?]?
        var names: [String] { (nodes ?? []).compactMap(\.self?.name) }
    }
    struct Label: Decodable { var name: String }
}
