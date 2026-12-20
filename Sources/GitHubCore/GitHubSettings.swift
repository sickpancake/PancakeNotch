import Foundation
import Observation

@MainActor
@Observable
public final class GitHubSettings {
    public var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: "github.enabled") } }
    public var showEarCount: Bool { didSet { defaults.set(showEarCount, forKey: "github.showEarCount") } }
    public var peekReviewRequested: Bool { didSet { defaults.set(peekReviewRequested, forKey: "github.peekReviewRequested") } }
    public var peekChecksFailed: Bool { didSet { defaults.set(peekChecksFailed, forKey: "github.peekChecksFailed") } }
    public var peekMerged: Bool { didSet { defaults.set(peekMerged, forKey: "github.peekMerged") } }
    public var peekMentioned: Bool { didSet { defaults.set(peekMentioned, forKey: "github.peekMentioned") } }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: "github.enabled") as? Bool ?? false
        showEarCount = defaults.object(forKey: "github.showEarCount") as? Bool ?? true
        peekReviewRequested = defaults.object(forKey: "github.peekReviewRequested") as? Bool ?? true
        peekChecksFailed = defaults.object(forKey: "github.peekChecksFailed") as? Bool ?? true
        peekMerged = defaults.object(forKey: "github.peekMerged") as? Bool ?? true
        peekMentioned = defaults.object(forKey: "github.peekMentioned") as? Bool ?? true
    }
}
