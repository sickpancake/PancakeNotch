import AppKit
import GitHubCore
import NotchCore
import Observation
import SwiftUI

public enum GitHubPage: String, Equatable {
    case pullRequests
    case issues
}

/// GitHub in the notch (issue #98): review requests and your pull requests, assigned and mentioned issues,
/// a count beside the notch while something needs you, and a strip when that changes.
@MainActor
@Observable
public final class GitHubModule: NotchModule {
    public let center: GitHubCenter
    public var page: GitHubPage = .pullRequests
    var peekAlert: GitHubAlert?

    @ObservationIgnored public private(set) weak var notch: NotchViewModel?
    /// Whether this copy peeks for alerts. The center tells one module, so Home's live copy doesn't.
    @ObservationIgnored private let peeks: Bool
    /// Rendering off-screen: a plain list instead of a scroll view.
    @ObservationIgnored public var isSnapshot = false
    @ObservationIgnored private var observationGeneration = 0
    /// A change while the notch was open elsewhere: the strip shows once it closes.
    @ObservationIgnored private var pendingAlert: GitHubAlert?
    /// Opening the notch asks GitHub again, whichever module it opens on.
    @ObservationIgnored private var notchWasExpanded = false

    public init(center: GitHubCenter, peeks: Bool = true) {
        self.center = center
        self.peeks = peeks
    }

    // MARK: NotchModule

    public var moduleID: String { "github" }
    public var title: String { String(localized: "GitHub", comment: "Module name") }
    public var symbol: String { "arrow.triangle.pull" }
    public var menuStatus: String? { GitHubText.summary(center) }

    public var isActive: Bool { center.settings.showEarCount && center.attention != nil }
    public var wantsFocus: Bool { waitsForYou }
    public var isIdleForOpening: Bool { center.attention == nil }
    public var waitsForYou: Bool {
        guard let mark = center.attention?.mark else { return false }
        return mark == .review || mark == .failing
    }
    public var accessibilityStatus: String? { center.attention.map(GitHubText.spoken) }

    public func attach(to notch: NotchViewModel?) {
        observationGeneration += 1
        self.notch = notch
        notchWasExpanded = notch?.state == .expanded
        guard notch != nil else {
            if peeks { center.onAlert = nil }
            return
        }
        if peeks {
            center.onAlert = { [weak self] alert in self?.alerted(alert) }
        }
        observeCenter()
        notch?.activityChanged()
    }

    public func expandedView(layout: NotchLayout) -> AnyView {
        AnyView(GitHubView(module: self, layout: GitHubLayout(layout)))
    }

    public var earConfiguration: CompactEarConfiguration? { CompactEarConfiguration() }

    public func compactEars(layout: NotchLayout) -> CompactEars? {
        CompactEars(main: AnyView(GitHubEar(module: self)))
    }

    public func peekView(layout: NotchLayout) -> AnyView? {
        peekAlert.map { AnyView(GitHubPeek(alert: $0)) }
    }

    public func notchDidOpen() {
        if notch?.selectedModule === self { pendingAlert = nil }
        center.refresh()
    }

    public func openedFromHome(_ kind: HomeWidgetKind) {
        page = center.pullRequests.isEmpty && !center.issues.isEmpty ? .issues : .pullRequests
    }

    // MARK: Following the center

    private func observeCenter() {
        let generation = observationGeneration
        withObservationTracking {
            _ = center.attention
            _ = center.settings.showEarCount
            _ = center.connection
            _ = center.pullRequests.count
            _ = center.issues.count
            _ = notch?.state
            _ = notch?.selectedModule?.moduleID
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.notch != nil, self.observationGeneration == generation else { return }
                let isExpanded = self.notch?.state == .expanded
                if isExpanded, !self.notchWasExpanded { self.center.refresh() }
                self.notchWasExpanded = isExpanded
                self.notch?.activityChanged()
                self.showPendingAlert()
                self.observeCenter()
            }
        }
    }

    private func alerted(_ alert: GitHubAlert) {
        guard let notch else { return }
        guard notch.state != .expanded else {
            if notch.selectedModule !== self { pendingAlert = alert }
            return
        }
        present(alert)
    }

    private func showPendingAlert() {
        guard let alert = pendingAlert, let notch else { return }
        guard notch.state != .expanded else {
            if notch.selectedModule === self { pendingAlert = nil }
            return
        }
        pendingAlert = nil
        present(alert)
    }

    private func present(_ alert: GitHubAlert) {
        guard let notch else { return }
        peekAlert = alert
        let spoken = "\(alert.title) \(GitHubText.peek(alert).verb) \(alert.repo) #\(alert.number)"
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        notch.peek(self, for: .seconds(4))
    }

    // MARK: Actions

    func user(_ action: () -> Void) {
        notch?.userInteracted()
        action()
    }

    func open(_ request: GitHubPullRequest, review: Bool = false) {
        user {
            var url = request.url
            if review, let files = URL(string: request.url.absoluteString + "/files") { url = files }
            center.open(url)
        }
    }

    func open(_ issue: GitHubIssue) {
        user { center.open(issue.url) }
    }

    func rerun(_ request: GitHubPullRequest) {
        user { center.rerun(request) }
    }

    func showPage(_ page: GitHubPage) {
        user { self.page = page }
    }

    public static func practice() -> GitHubModule {
        GitHubModule(center: GitHubCenter.practice())
    }
}
