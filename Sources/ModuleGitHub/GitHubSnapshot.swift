import GitHubCore
import NotchCore

/// Notch states for the off-screen snapshot: GitHub's ear, a review-request strip, its pull request and
/// issue pages, All caught up, and Connect GitHub.
@MainActor
public enum GitHubSnapshot {
    public static func module(page: GitHubPage = .pullRequests, empty: Bool = false, signedOut: Bool = false, filteredOut: Bool = false) -> GitHubModule {
        let center = filteredOut ? GitHubCenter.practiceFilteredOut() : signedOut ? GitHubCenter.practiceSignedOut() : empty ? GitHubCenter.practiceEmpty() : GitHubCenter.practice()
        let module = GitHubModule(center: center, peeks: false)
        module.page = page
        module.isSnapshot = true
        return module
    }

    /// - Parameter others: other modules to show beside it (Now Playing).
    public static func models(layout: NotchLayout, others: () -> [any NotchModule]) -> [NotchViewModel] {
        func model(_ state: NotchState, _ modules: [any NotchModule], setUp: (NotchViewModel) -> Void = { _ in }) -> NotchViewModel {
            let model = NotchViewModel(layout: layout, state: state, arrangement: ModuleArrangement())
            model.modules = modules
            setUp(model)
            return model
        }
        let peeked = module()
        if let request = peeked.center.pullRequests.first {
            peeked.peekAlert = GitHubAlert(kind: .reviewRequested, title: request.title, repo: request.repo, number: request.number, url: request.url)
        }
        return [
            model(.compact, [module()]),
            model(.compact, others() + [module()]),
            model(.compact, [peeked]) { $0.peekForSnapshot($0.modules[0]) },
            model(.expanded, [module()]),
            model(.expanded, [module(page: .issues)]),
            model(.expanded, [module(empty: true)]),
            model(.expanded, [module(filteredOut: true)]),
            model(.expanded, [module(signedOut: true)]),
        ]
    }
}
