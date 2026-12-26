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
    /// Changes while the notch is open elsewhere, or while one strip is already up, show one at a time.
    @ObservationIgnored private var queuedAlerts: [GitHubAlert] = []
    @ObservationIgnored private var presentingAlert = false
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
            queuedAlerts = []
            presentingAlert = false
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

    public var peekSummary: String? {
        guard let peekAlert else { return nil }
        let text = GitHubText.peek(peekAlert)
        return text.subject + " " + text.verb + " · \(peekAlert.repo) #\(peekAlert.number)"
    }

    public func notchDidOpen() {
        if notch?.selectedModule === self { queuedAlerts = [] }
        center.refreshIfStale()
    }

    public func openedFromHome(_ kind: HomeWidgetKind) {
        page = center.visiblePullRequests.isEmpty && !center.visibleIssues.isEmpty ? .issues : .pullRequests
    }

    // MARK: Following the center

    private func observeCenter() {
        let generation = observationGeneration
        withObservationTracking {
            _ = center.attention
            _ = center.settings.showEarCount
            _ = center.connection
            _ = center.visiblePullRequests.count
            _ = center.visibleIssues.count
            _ = notch?.state
            _ = notch?.selectedModule?.moduleID
            _ = notch?.peekModuleID
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.notch != nil, self.observationGeneration == generation else { return }
                if self.notch?.peekModuleID != self.moduleID { self.presentingAlert = false }
                let isExpanded = self.notch?.state == .expanded
                if isExpanded, !self.notchWasExpanded { self.center.refreshIfStale() }
                self.notchWasExpanded = isExpanded
                self.notch?.activityChanged()
                self.showNextAlert()
                self.observeCenter()
            }
        }
    }

    private func alerted(_ alert: GitHubAlert) {
        queuedAlerts.append(alert)
        showNextAlert()
    }

    private func showNextAlert() {
        guard !presentingAlert, let alert = queuedAlerts.first, let notch else { return }
        guard notch.state != .expanded else {
            if notch.selectedModule === self { queuedAlerts = [] }
            return
        }
        guard notch.peekModuleID == nil else { return }
        queuedAlerts.removeFirst()
        guard present(alert) else {
            queuedAlerts.insert(alert, at: 0)
            return
        }
        presentingAlert = true
    }

    private func present(_ alert: GitHubAlert) -> Bool {
        guard let notch else { return false }
        peekAlert = alert
        guard notch.peek(self, for: .seconds(4), waitingForOtherPeeks: true) else { return false }
        let spoken = "\(alert.title) \(GitHubText.peek(alert).verb) \(alert.repo) #\(alert.number)"
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        return true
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
