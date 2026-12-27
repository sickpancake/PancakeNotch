import AppKit
import Foundation
import Learn
import NotchCore
import Observation

/// What a search result is: its group in the results.
enum AppSearchKind: Int, CaseIterable, Sendable {
    case page, module, setting, shortcut, lesson, help

    var groupTitle: String {
        switch self {
        case .page: String(localized: "Pages")
        case .module: String(localized: "Modules")
        case .setting: String(localized: "Settings")
        case .shortcut: String(localized: "Keyboard Shortcuts")
        case .lesson: String(localized: "Lessons")
        case .help: String(localized: "Help")
        }
    }
}

/// Where a search result takes you.
enum AppSearchDestination: Hashable, Sendable {
    /// A page of the window; `row` scrolls into view and lights up.
    case page(AppSection, row: String? = nil)
    /// A module's card on Modules, or a row in its settings (the card while the module is off).
    case module(String, row: String? = nil)
    case lesson(LessonID)
}

/// One thing the search finds.
struct AppSearchItem: Identifiable, Hashable, Sendable {
    let id: String
    let kind: AppSearchKind
    let title: String
    /// Where it lives, shown beside it ("Keep Awake", "Notch").
    let place: String
    let symbol: String
    /// Other names for it, as strong as the title ("Music" for Now Playing).
    var aliases: [String] = []
    /// Other words people type for it.
    var keywords: [String] = []
    /// Words that find it less strongly: a lesson's summary and steps.
    var details: [String] = []
    /// Its keys, shown instead of the place ("⌘K").
    var keys: String?
    let destination: AppSearchDestination
    /// A module it shows only while on (Statistics' AI usage): while that's off, it says Off and goes to the card.
    var needsModule: String?

    /// Where picking it goes: the module's card while a module it needs is off.
    func landing(isOn: (String) -> Bool) -> AppSearchDestination {
        if let needsModule, !isOn(needsModule) { return .module(needsModule) }
        return destination
    }

    /// The way there, shown under the title ("Modules › Now Playing › Settings"), as the sidebar names it.
    var breadcrumb: [String] {
        let settings = String(localized: "Settings", comment: "The sidebar's group of General, Notch and Keyboard")
        let inSettings: Set<AppSection> = [.general, .notch, .keyboard]
        switch destination {
        case .page(let page, _) where kind == .page && place.isEmpty:
            let sidebar = String(localized: "Sidebar", comment: "Breadcrumb for a page of the window, which lives in the sidebar")
            return inSettings.contains(page) ? [sidebar, settings] : [sidebar]
        case .page(let page, _):
            return inSettings.contains(page) ? [settings, page.title] : [page.title]
        case .module(_, nil):
            return [AppSection.modules.title]
        case .module("calendar", "calendar.add"):
            return [AppSection.modules.title, place]
        case .module:
            return [AppSection.modules.title, place, settings]
        case .lesson:
            return [AppSection.learn.title]
        }
    }

    /// The module it belongs to, so a result can say the module is off.
    var moduleID: String? {
        if case .module(let id, _) = destination { id } else { needsModule }
    }
}

/// The ⌘K search over the app window (ADR-0047): what's typed, the results in groups, the highlighted one,
/// and the last few picks. Nothing is searched until it opens.
@MainActor
@Observable
final class AppSearch {
    struct Group: Identifiable, Equatable {
        let title: String
        let items: [AppSearchItem]
        var id: String { title }
    }

    private(set) var isOpen = false
    /// The words typed; each change searches again and highlights the first result.
    var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    /// Recent picks and the pages before anything is typed, then the matches grouped by kind.
    private(set) var groups: [Group] = []
    /// The highlighted result's place in `results`.
    private(set) var selection = 0
    /// The last few results picked, newest first (IDs, kept only on this Mac).
    private(set) var recentIDs: [String]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let items: [AppSearchItem]
    @ObservationIgnored private let ranking: SearchRanking

    static let recentsKey = "searchRecents"
    static let recentsLimit = 5
    /// Enough to find anything without a list too long to read.
    static let resultsLimit = 40

    init(defaults: UserDefaults = .standard, items: [AppSearchItem]? = nil) {
        self.defaults = defaults
        let catalogItems = items ?? AppSearchCatalog.items(hasPhysicalNotch: NSScreen.notchScreen?.notchGeometry != nil)
        self.items = catalogItems
        ranking = AppSearchCatalog.makeRanking(catalogItems)
        recentIDs = (defaults.stringArray(forKey: Self.recentsKey) ?? []).prefix(Self.recentsLimit).map { $0 }
    }

    /// Every result in the order the arrow keys walk them.
    var results: [AppSearchItem] { groups.flatMap(\.items) }

    var selected: AppSearchItem? {
        let results = results
        return results.indices.contains(selection) ? results[selection] : nil
    }

    /// Opens on an empty search, so it starts with the recent picks and the pages.
    func open() {
        query = ""
        refresh()
        isOpen = true
    }

    func close() {
        isOpen = false
    }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    /// ↑ and ↓: stops at the first and last result rather than wrapping, like the system's lists.
    func move(_ step: Int) {
        let count = results.count
        guard count > 0 else { return }
        selection = min(max(selection + step, 0), count - 1)
    }

    /// The pointer resting on a result highlights it, so Return and a click agree.
    func highlight(_ item: AppSearchItem) {
        if let index = results.firstIndex(of: item) { selection = index }
    }

    /// Esc: clears the words first, then closes.
    func escape() {
        if query.isEmpty { close() } else { query = "" }
    }

    /// Remembers the pick, closes, and says where to go.
    func choose(_ item: AppSearchItem) -> AppSearchDestination {
        remember(item.id)
        close()
        return item.destination
    }

    func remember(_ id: String) {
        recentIDs = Array(([id] + recentIDs.filter { $0 != id }).prefix(Self.recentsLimit))
        defaults.set(recentIDs, forKey: Self.recentsKey)
    }

    private func refresh() {
        selection = 0
        // Spaces and punctuation alone are no search yet (the ranking splits words the same way).
        guard query.contains(where: { $0.isLetter || $0.isNumber }) else {
            // Picks of things that no longer exist (a removed setting) just drop out.
            let recent = recentIDs.compactMap { id in items.first { $0.id == id } }
            // A page picked recently shows once, under Recent.
            let pages = items.filter { $0.kind == .page && $0.place.isEmpty && !recent.contains($0) }
            groups = (recent.isEmpty ? [] : [Group(title: String(localized: "Recent"), items: recent)])
                + [Group(title: AppSearchKind.page.groupTitle, items: pages)]
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let found = ranking.search(query).prefix(Self.resultsLimit).compactMap { byID[$0.id] }
        // Groups in the order of their best match; results keep their rank inside a group.
        var order: [AppSearchKind] = []
        for item in found where !order.contains(item.kind) { order.append(item.kind) }
        groups = order.map { kind in Group(title: kind.groupTitle, items: found.filter { $0.kind == kind }) }
    }
}

extension AppNavigation {
    /// Takes the window to a search result: the page, the module card or its settings (only while the module
    /// is on, else the card with its switch), or the lesson. The row it points at lights up when it shows.
    func go(to destination: AppSearchDestination, isOn: (String) -> Bool) {
        switch destination {
        case .page(let page, let row):
            point(at: row)
            section = page
        case .module("calendar", "calendar.add") where isOn("calendar"):
            point(at: "calendar.add")
            openCalendarEvent()
        case .module(let moduleID, let row):
            let showsRow = row != nil && isOn(moduleID)
            point(at: showsRow ? row ?? "" : ModulesView.cardAnchor(moduleID))
            openModule(moduleID, showingSettings: showsRow)
        case .lesson(let lesson):
            point(at: nil)
            open(lesson)
        }
    }
}
