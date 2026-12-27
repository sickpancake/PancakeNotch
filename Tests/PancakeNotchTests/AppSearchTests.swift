import AppKit
import Foundation
import Learn
import NotchCore
import SwiftUI
import Testing
@testable import PancakeNotch

@MainActor
struct AppSearchTests {
    @Test(arguments: [
        ("music", "module.nowPlaying"),
        ("musci", "module.nowPlaying"),
        ("song", "module.nowPlaying"),
        ("startup", "general.launchAtLogin"),
        ("launch at login", "general.launchAtLogin"),
        ("laucnh", "general.launchAtLogin"),
        ("hotkey", "page.keyboard"),
        ("shortcut", "page.keyboard"),
        ("how do i change the shortcut", "page.keyboard"),
        ("batery", "keepAwake.battery"),
        ("low battery", "keepAwake.battery"),
        ("ai", "module.aiUsage"),
        ("tokens", "module.aiUsage"),
        ("airdrop", "shelf.airDrop"),
        ("clipboard", "module.shelf"),
        ("shelf", "module.shelf"),
        ("sleep", "module.keepAwake"),
        ("caffeine", "module.keepAwake"),
        ("timer", "module.timer"),
        ("stopwatch", "module.timer"),
        ("alarm", "module.timer"),
        ("notes", "module.notes"),
        ("todo", "module.notes"),
        ("meetings", "module.calendar"),
        ("add event", "calendar.add"),
        ("codex", "module.agents"),
        ("devin", "module.agents"),
        ("agents", "module.agents"),
        ("update", "general.updates"),
        ("version", "page.about"),
        ("delay", "notch.openDelay"),
        ("theme", "notch.theme"),
        ("liquid glass", "notch.theme"),
        ("frosted", "notch.theme"),
        ("haptic", "notch.haptic"),
        ("full screen", "notch.fullScreen"),
        ("privacy", "about.privacy"),
        ("statistics", "page.statistics"),
        ("memory", "statistics.health"),
        ("screenshot", "shelf.screenshots"),
        ("convert", "shelf.convert"),
        ("pdf", "shelf.wordToPDF"),
        ("sound bars", "nowPlaying.soundBars"),
        ("visualizer", "nowPlaying.soundBars"),
        ("menu bar", "general.menuBarIcon"),
        ("reduce motion", "general.reduceMotion"),
        ("welcome", "about.welcome"),
        ("lesson", "page.learn"),
        ("widgets", "page.home"),
        ("help", "page.help"),
    ])
    func goldenQuery(_ query: String, _ expected: String) throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.query = query
            #expect(search.results.first?.id == expected, "Query: \(query)")
        }
    }

    @Test func unrelatedResultsStayOut() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.query = "ai"
            let aiResults = search.results.prefix(3).map(\.id)
            #expect(!aiResults.contains("shelf.airDrop"))

            search.query = "music"
            let trackpadResults = search.results.filter { $0.title.localizedCaseInsensitiveContains("trackpad") }
            #expect(trackpadResults.map(\.id).isEmpty)

            search.query = "zzqx"
            #expect(search.groups.isEmpty)
        }
    }

    @Test func everyItemIsFindableByTitle() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults, items: AppSearchCatalog.items)
            for item in AppSearchCatalog.items {
                search.query = item.title
                // Other things with the same name don't count against it.
                let distinct = { (result: AppSearchItem) in
                    result.id == item.id || result.title.caseInsensitiveCompare(item.title) != .orderedSame
                }
                // Results show grouped by kind, so it must lead its group and be in the first screenful (8 rows).
                let group = search.groups.first { $0.items.contains(item) }
                let visible = search.results.filter(distinct).prefix(8).map(\.id)
                #expect(group?.items.first(where: distinct)?.id == item.id && visible.contains(item.id),
                        "\(item.id) for \(item.title), group: \(group?.title ?? "none"), first results: \(visible)")
            }
        }
    }

    @Test func virtualNotchSearchOnlyExistsWithoutAPhysicalNotch() throws {
        let notchless = AppSearchCatalog.items(hasPhysicalNotch: false)
        #expect(notchless.contains { $0.id == "notch.virtualNotch" })

        let physical = AppSearchCatalog.items(hasPhysicalNotch: true)
        #expect(!physical.contains { $0.id == "notch.virtualNotch" })
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults, items: physical)
            search.query = "virtual notch"
            #expect(!search.results.contains { $0.id == "notch.virtualNotch" })
        }
    }

    @Test func catalogIDsAndDestinationsAreValid() {
        let items = AppSearchCatalog.items
        let duplicateIDs = Dictionary(grouping: items, by: \.id).filter { $0.value.count > 1 }.keys.sorted()
        #expect(duplicateIDs.isEmpty)
        let lessonIDs = Set(Lesson.all.map(\.id))
        for item in items {
            switch item.destination {
            case .module(let id, _):
                #expect(ModuleArrangement.knownModules.contains(id), "\(item.id) points to unknown module \(id)")
            case .lesson(let id):
                #expect(lessonIDs.contains(id), "\(item.id) points to unknown lesson \(id)")
            case .page:
                break
            }
            if item.kind == .shortcut {
                guard case .page(.keyboard, row: .some) = item.destination else {
                    Issue.record("\(item.id) should point to a Keyboard row, got \(item.destination)")
                    continue
                }
            }
            if item.kind == .help {
                guard case .page(.help, row: .some) = item.destination else {
                    Issue.record("\(item.id) should point to a Help row, got \(item.destination)")
                    continue
                }
            }
        }
    }

    @Test func catalogRowsAndSourceTargetsAgree() throws {
        let sources = appSources
        let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let pattern = try NSRegularExpression(pattern: #"\.searchTarget\(\s*"([^"\\]+)""#)
        var sourceIDs: Set<String> = []
        for case let file as URL in enumerator where file.pathExtension == "swift" {
            sourceIDs.formUnion(matches(of: pattern, in: try String(contentsOf: file, encoding: .utf8)))
        }
        try #require(!sourceIDs.isEmpty)

        let catalogIDs = Set(AppSearchCatalog.items.compactMap { item in
            switch item.destination {
            case .page(_, let row), .module(_, let row): row
            case .lesson: nil
            }
        })
        let missingTargets = catalogIDs.subtracting(sourceIDs).sorted()
        let orphanTargets = sourceIDs.subtracting(catalogIDs).sorted()
        #expect(missingTargets.isEmpty, "Catalog rows without a .searchTarget literal")
        #expect(orphanTargets.isEmpty, "Source targets without a catalog row")
    }

    @Test func settingsRowTitlesAreSearchable() throws {
        let exempt: Set<String> = [
            "Waiting for your approval",
            "On for your whole Mac",
            "Showing solid black for now",
            "Check for updates automatically",
            #"Version \(version) is ready"#,
            "Check for updates now",
            "This copy can't check for updates",
            "Devin cloud",
            "No accounts found on this Mac",
        ]
        let catalogTitles = Set(AppSearchCatalog.items.map(\.title))
        let pattern = try NSRegularExpression(
            pattern: #"\b(?:SettingsRow|SettingsRowLabel|DelayRow)\(\s*title:\s*(?:String\(\s*localized:\s*)?"((?:[^"\\]|\\.)*)""#
        )
        let appWindow = appSources.appending(path: "AppWindow", directoryHint: .isDirectory)
        let files = try FileManager.default.contentsOfDirectory(at: appWindow, includingPropertiesForKeys: nil)
        var missing = Set<String>()
        var checked = Set<String>()
        for file in files where file.pathExtension == "swift" && !["HelpView.swift", "OnboardingView.swift"].contains(file.lastPathComponent) {
            let source = try String(contentsOf: file, encoding: .utf8)
            for literal in matches(of: pattern, in: source) where !exempt.contains(literal) {
                let title = literal.replacingOccurrences(of: #"\""#, with: "\"")
                checked.insert(title)
                if !catalogTitles.contains(title) { missing.insert("\(file.lastPathComponent): \(title)") }
            }
        }
        try #require(!checked.isEmpty)
        let missingTitles = missing.sorted()
        #expect(missingTitles.isEmpty, "Settings row titles missing from search")
    }

    @Test func openResetsSearchAndShowsPagesAfterUniqueRecentPicks() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            let pageIDs = AppSection.allCases.map { "page.\($0.rawValue)" }
            search.open()
            #expect(search.groups.map(\.title) == ["Pages"])
            #expect(search.results.map(\.id) == pageIDs)

            search.remember("page.notch")
            search.remember("module.nowPlaying")
            search.query = "music"
            search.move(1)
            search.close()
            search.open()

            #expect(search.isOpen)
            #expect(search.query.isEmpty)
            #expect(search.selection == 0)
            #expect(search.groups.map(\.title) == ["Recent", "Pages"])
            #expect(search.groups.first?.items.map(\.id) == ["module.nowPlaying", "page.notch"])
            #expect(search.groups.last?.items.map(\.id) == pageIDs.filter { $0 != "page.notch" })
            let resultIDs = search.results.map(\.id)
            #expect(Set(resultIDs).count == resultIDs.count)
        }
    }

    @Test func movementClampsAndQueryChangesResetSelection() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.open()
            let last = try #require(search.results.last)
            search.move(-1)
            #expect(search.selection == 0)
            search.move(1)
            #expect(search.selection == 1)
            search.highlight(last)
            #expect(search.selected == last)
            search.move(1)
            #expect(search.selection == search.results.count - 1)
            #expect(search.selected == last)

            search.query = "music"
            #expect(search.selection == 0)
            #expect(search.selected == search.results.first)
            search.query = "zzqx"
            search.move(1)
            search.move(-1)
            #expect(search.selection == 0)
            #expect(search.selected == nil)
        }
    }

    @Test func closingSearchDuringTheAnnouncementPausePostsNothing() async throws {
        let suite = "PancakeNotch.AppSearchTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let search = AppSearch(defaults: defaults)
        search.open()
        search.query = "music"

        async let closedAnnouncement = search.announceResultsAfterPause(debounce: .milliseconds(200))
        try await Task.sleep(for: .milliseconds(50))
        search.close()
        #expect(await closedAnnouncement == nil)

        search.open()
        search.query = "music"
        #expect(await search.announceResultsAfterPause(debounce: .milliseconds(1)) != nil)
    }

    @Test func escapeClearsBeforeClosingAndToggleWorksBothWays() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.toggle()
            #expect(search.isOpen)
            search.query = "music"
            search.escape()
            #expect(search.query.isEmpty)
            #expect(search.isOpen)
            search.escape()
            #expect(!search.isOpen)
            search.toggle()
            #expect(search.isOpen)
            search.toggle()
            #expect(!search.isOpen)
        }
    }

    @Test func choosingAResultClosesSearchAndReturnsItsDestination() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.remember("page.home")
            search.open()
            let item = try #require(search.results.first { $0.id == "page.general" })
            #expect(search.choose(item) == item.destination)
            #expect(!search.isOpen)
            #expect(search.recentIDs == [item.id, "page.home"])
        }
    }

    @Test func recentPicksAreDeduplicatedCappedAndRestored() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            for id in ["page.overview", "page.modules", "page.home", "page.learn", "page.general", "page.notch", "page.home"] {
                search.remember(id)
            }
            let expected = ["page.home", "page.notch", "page.general", "page.learn", "page.modules"]
            #expect(AppSearch.recentsLimit == expected.count)
            #expect(search.recentIDs == expected)
            #expect(defaults.stringArray(forKey: AppSearch.recentsKey) == expected)
            #expect(AppSearch(defaults: defaults).recentIDs == expected)

            defaults.set(["removed.setting", "page.notch"], forKey: AppSearch.recentsKey)
            let reloaded = AppSearch(defaults: defaults)
            reloaded.open()
            #expect(reloaded.groups.first?.title == "Recent")
            #expect(reloaded.groups.first?.items.map(\.id) == ["page.notch"])
            defaults.set(["removed.setting"], forKey: AppSearch.recentsKey)
            let unknownOnly = AppSearch(defaults: defaults)
            unknownOnly.open()
            #expect(unknownOnly.groups.map(\.title) == ["Pages"])
        }
    }

    @Test func spacesAndPunctuationShowTheSameGroupsAsAnEmptyQuery() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.remember("page.notch")
            search.open()
            let emptyGroups = search.groups
            for query in ["   ", "...?!", " - … ! "] {
                search.query = query
                #expect(search.groups == emptyGroups, "Query: \(query.debugDescription)")
            }
        }
    }

    @Test func groupsAreOrderedByBestMatchAndKeepRankOrderInside() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.query = "ai"
            #expect(search.groups.first?.title == "Modules")
            let rankingIDs = AppSearchCatalog.ranking.search("ai").prefix(AppSearch.resultsLimit).map(\.id)
            let itemsByID = Dictionary(grouping: AppSearchCatalog.items, by: \.id)
            var expectedTitles: [String] = []
            for id in rankingIDs {
                let item = try #require(itemsByID[id]?.first)
                let title = item.kind.groupTitle
                if !expectedTitles.contains(title) { expectedTitles.append(title) }
            }
            #expect(search.groups.map(\.title) == expectedTitles)
            for group in search.groups {
                let expectedIDs = rankingIDs.filter { itemsByID[$0]?.first?.kind.groupTitle == group.title }
                #expect(group.items.map(\.id) == expectedIDs, "Group: \(group.title)")
            }
        }
    }

    @Test func resultLimitAppliesAcrossGroups() throws {
        try withDefaults { defaults in
            #expect(AppSearch.resultsLimit == 40)
            let items = (0...AppSearch.resultsLimit).map { index in
                AppSearchItem(id: "fixture.\(index)", kind: index.isMultiple(of: 2) ? .page : .setting,
                              title: "Match", place: "", symbol: "", destination: .page(.overview))
            }
            let search = AppSearch(defaults: defaults, items: items)
            search.query = "match"
            #expect(search.groups.count == 2)
            #expect(search.results.count == AppSearch.resultsLimit)
            #expect(Set(search.results.map(\.id)) == Set(items.dropLast().map(\.id)))
        }
    }

    @Test func navigationClaimsARowOncePerPick() throws {
        try withDefaults { defaults in
            let navigation = AppNavigation(defaults: defaults)
            let row = "general.launchAtLogin"
            let destination = AppSearchDestination.page(.general, row: row)
            navigation.go(to: destination, isOn: { _ in true })
            #expect(navigation.section == .general)
            #expect(navigation.target == row)
            #expect(!navigation.claim("general.menuBarIcon"))
            #expect(navigation.claim(row))
            #expect(!navigation.claim(row))

            let firstRequest = navigation.targetRequest
            navigation.go(to: destination, isOn: { _ in true })
            #expect(navigation.targetRequest > firstRequest)
            #expect(navigation.claim(row))
        }
    }

    @Test func navigatingToAWholePageLeavesNoClaimableRow() throws {
        try withDefaults { defaults in
            let navigation = AppNavigation(defaults: defaults)
            let previousRow = "general.launchAtLogin"
            navigation.go(to: .page(.general, row: previousRow), isOn: { _ in true })
            navigation.go(to: .page(.statistics), isOn: { _ in true })
            #expect(navigation.section == .statistics)
            #expect(!navigation.claim("statistics.health"))
            let claimedPreviousRow = navigation.claim(previousRow)
            #expect(!claimedPreviousRow, "A page without a row must cancel the unclaimed previous row")
        }
    }

    @Test func navigationPointsToModuleSettingsOnlyWhenAvailable() throws {
        try withDefaults { defaults in
            let navigation = AppNavigation(defaults: defaults)
            let shelf = AppSearchDestination.module("shelf", row: "shelf.airDrop")
            navigation.go(to: shelf, isOn: { $0 == "shelf" })
            #expect(navigation.section == .modules)
            #expect(navigation.focusedModule == "shelf")
            #expect(navigation.focusShowsSettings)
            #expect(navigation.target == "shelf.airDrop")

            navigation.go(to: shelf, isOn: { _ in false })
            #expect(navigation.section == .modules)
            #expect(navigation.focusedModule == "shelf")
            #expect(!navigation.focusShowsSettings)
            #expect(navigation.target == ModulesView.cardAnchor("shelf"))

            navigation.go(to: .module("timer"), isOn: { _ in true })
            #expect(navigation.section == .modules)
            #expect(navigation.focusedModule == "timer")
            #expect(!navigation.focusShowsSettings)
            #expect(navigation.target == ModulesView.cardAnchor("timer"))
        }
    }

    @Test func calendarSearchSeparatesVisibilityFromAddingAnEvent() throws {
        try withDefaults { defaults in
            let navigation = AppNavigation(defaults: defaults)
            let add = try #require(AppSearchCatalog.items.first { $0.id == "calendar.add" })
            let shown = try #require(AppSearchCatalog.items.first { $0.id == "calendar.shown" })

            navigation.go(to: shown.destination, isOn: { _ in true })
            #expect(navigation.focusShowsSettings && !navigation.showsCalendarEventForm)
            navigation.go(to: add.destination, isOn: { _ in false })
            #expect(!navigation.focusShowsSettings && !navigation.showsCalendarEventForm)
            #expect(navigation.target == ModulesView.cardAnchor("calendar"))
            navigation.go(to: add.destination, isOn: { _ in true })
            #expect(navigation.focusedModule == "calendar")
            #expect(navigation.showsCalendarEventForm && !navigation.focusShowsSettings)
            #expect(navigation.target == "calendar.add")
            navigation.openModule("timer")
            #expect(!navigation.showsCalendarEventForm)
        }
    }

    @Test func navigationOpensTheRequestedLesson() throws {
        try withDefaults { defaults in
            let navigation = AppNavigation(defaults: defaults)
            navigation.go(to: .lesson(.shelf), isOn: { _ in true })
            #expect(navigation.section == .learn)
            #expect(navigation.lesson == .shelf)
        }
    }

    @Test func fieldCoordinatorHandlesSearchKeysOnly() {
        enum Action: Equatable { case move(Int), submit, escape }
        var actions: [Action] = []
        let searchField = AppSearchField(text: .constant(""), placeholder: "Search",
                                         onMove: { actions.append(.move($0)) },
                                         onSubmit: { actions.append(.submit) }, onEscape: { actions.append(.escape) })
        let coordinator = searchField.makeCoordinator()
        let field = NSTextField()
        let editor = NSTextView()
        let commands: [(Selector, Action)] = [
            (#selector(NSResponder.moveDown(_:)), .move(1)),
            (#selector(NSResponder.moveUp(_:)), .move(-1)),
            (#selector(NSResponder.insertNewline(_:)), .submit),
            (#selector(NSResponder.cancelOperation(_:)), .escape),
        ]
        for (selector, action) in commands {
            #expect(coordinator.control(field, textView: editor, doCommandBy: selector))
            #expect(actions == [action], "Selector: \(selector)")
            actions.removeAll()
        }
        #expect(!coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(actions.isEmpty)
    }

    private func withDefaults(_ run: (UserDefaults) throws -> Void) throws {
        let suite = "PancakeNotch.AppSearchTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try run(defaults)
    }

    private var appSources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/PancakeNotch", directoryHint: .isDirectory)
    }

    private func matches(of pattern: NSRegularExpression, in source: String) -> [String] {
        pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap { match in
            Range(match.range(at: 1), in: source).map { String(source[$0]) }
        }
    }

    @Test func breadcrumbsSayTheWayThere() throws {
        let byID = Dictionary(uniqueKeysWithValues: AppSearchCatalog.items.map { ($0.id, $0) })
        #expect(try #require(byID["page.overview"]).breadcrumb == ["Sidebar"])
        #expect(try #require(byID["page.notch"]).breadcrumb == ["Sidebar", "Settings"])
        #expect(try #require(byID["general.launchAtLogin"]).breadcrumb == ["Settings", "General"])
        #expect(try #require(byID["module.nowPlaying"]).breadcrumb == ["Modules"])
        #expect(try #require(byID["nowPlaying.soundBars"]).breadcrumb == ["Modules", "Now Playing", "Settings"])
        #expect(try #require(byID["statistics.health"]).breadcrumb == ["Statistics"])
        #expect(try #require(byID["keyboard.search"]).breadcrumb == ["Settings", "Keyboard"])
        #expect(try #require(byID["lesson.shelf"]).breadcrumb == ["Learn"])
        #expect(try #require(byID["help.notch"]).breadcrumb == ["Help"])
        #expect(AppSearchCatalog.items.allSatisfy { !$0.breadcrumb.isEmpty && !$0.breadcrumb.contains("") })
    }

    @Test func shortWholeWordsStillFindLongerWords() throws {
        try withDefaults { defaults in
            let search = AppSearch(defaults: defaults)
            search.query = "key"
            #expect(search.results.contains { $0.id == "page.keyboard" })
            search.query = "bar"
            #expect(search.results.contains { $0.id == "nowPlaying.soundBars" })
        }
    }

    @Test func rowsThatShowOnlySometimesLandSomewhereThatAlwaysShows() throws {
        let byID = Dictionary(uniqueKeysWithValues: AppSearchCatalog.items.map { ($0.id, $0) })
        #expect(try #require(byID["nowPlaying.barsShow"]).destination == .module("nowPlaying", row: "nowPlaying.soundBars"))
        #expect(try #require(byID["nowPlaying.audioRecording"]).destination == .module("nowPlaying", row: "nowPlaying.soundBars"))
        #expect(try #require(byID["shelf.copiesToKeep"]).destination == .module("shelf", row: "shelf.clipboard"))
        #expect(try #require(byID["keepAwake.plugIn"]).destination == .module("keepAwake", row: "keepAwake.battery"))

        let aiUsage = try #require(byID["statistics.aiUsage"])
        #expect(aiUsage.moduleID == "aiUsage")
        #expect(aiUsage.landing(isOn: { _ in false }) == .module("aiUsage"))
        #expect(aiUsage.landing(isOn: { _ in true }) == .page(.statistics, row: "statistics.aiUsage"))
    }

    @Test func aPickedRowThatNeverShowsExpires() async throws {
        let suite = "PancakeNotch.AppSearchTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let navigation = AppNavigation(defaults: defaults)
        navigation.targetLifetime = .milliseconds(10)
        navigation.go(to: .module("shelf", row: "shelf.clipboard"), isOn: { _ in true })
        try await Task.sleep(for: .milliseconds(200))
        #expect(!navigation.claim("shelf.clipboard"))
    }
}
