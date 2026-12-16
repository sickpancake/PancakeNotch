import Testing
@testable import NotchCore

/// Editor transaction replays against production HomeSettings/HomeHistory.
/// View-only cancellation and focus cannot be called through these APIs; see verify-home-editor.
@Suite @MainActor struct HomeReplayEditor {
    func unwrap(_ value: HomeLayout?) throws -> HomeLayout { try #require(value) }

    func settings(_ layout: HomeLayout = .default) -> HomeSettings {
        let home = HomeSettings(); home.layout = layout; return home
    }

    @Test func undoRedoExactAndNewEditClearsRedo() throws {
        let home = settings()
        let before = home.layout
        home.edit { $0.adding(.statistics) }
        let after = home.layout
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(home.layout == before)
        home.layout = try unwrap(home.history.redo(current: home.layout))
        #expect(home.layout == after)
        home.layout = try unwrap(home.history.undo(current: home.layout))
        home.edit { $0.adding(.battery) }
        #expect(!home.history.canRedo)
    }

    @Test func refusalAndNoOpPreserveBothStacks() throws {
        let home = settings()
        home.edit { $0.adding(.statistics) }
        home.layout = try unwrap(home.history.undo(current: home.layout))
        let before = home.layout, stack = home.history
        #expect(home.edit { $0.adding(.timer) } == .alreadyOnHome)
        #expect(home.layout == before && home.history == stack)
        #expect(home.edit { $0.inserting(.allModules, size: .small, at: .init(page: 0, column: 0, row: 0)) } == .unsupportedSize)
        #expect(home.layout == before && home.history == stack)
        home.edit { .success($0) }
        #expect(home.layout == before && home.history == stack)
    }

    @Test func fullRefusalHasNoHistory() {
        let home = settings()
        let before = home.layout
        #expect(home.edit { _ in .failure(.full) } == .full)
        #expect(home.layout == before && !home.history.canUndo)
    }

    @Test func presetsAndResetUndoInOneStep() throws {
        for preset in HomePreset.allCases {
            let home = settings(HomePreset.work.layout)
            home.layout.statisticsMetric = "listeningThisWeek"
            let before = home.layout
            home.edit { .success($0.applying(preset)) }
            let after = home.layout
            if after != before {
                home.layout = try unwrap(home.history.undo(current: home.layout))
                #expect(home.layout == before)
                home.layout = try unwrap(home.history.redo(current: home.layout))
                #expect(home.layout == after)
            }
            let preReset = home.layout
            home.edit { _ in .success(.default) }
            if preReset != .default {
                home.layout = try unwrap(home.history.undo(current: home.layout))
                #expect(home.layout == preReset)
            }
        }
    }

    @Test func previewsNeverWriteAndDuplicateGalleryAddRefused() throws {
        let home = settings()
        let before = home.layout
        _ = home.layout.previewMoving(.timer, to: .init(page: 1, column: 0, row: 0))
        _ = home.layout.previewInserting(.statistics, size: .small, at: .init(page: 2, column: 0, row: 0))
        #expect(home.layout == before && !home.history.canUndo)
        home.edit { $0.adding(.statistics) }
        let after = home.layout, stack = home.history
        #expect(home.layout.contains(.statistics))
        #expect(home.edit { $0.adding(.statistics) } == .alreadyOnHome)
        #expect(home.layout == after && home.history == stack)
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(!home.layout.contains(.statistics))
    }

    @Test func statisticsSurvivesMoveResizeUndo() throws {
        let home = settings(HomeLayout(placements: [.init(kind: .statistics, size: .small, slot: .init(page: 0, column: 0, row: 0))], statisticsMetric: "shelvedThisWeek"))
        let initial = home.layout
        home.edit { $0.movingToPage(.statistics, page: 2) }
        let moved = home.layout
        home.edit { $0.resizing(.statistics, to: .medium) }
        #expect(home.layout.statisticsMetric == initial.statisticsMetric)
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(home.layout == moved)
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(home.layout == initial)
    }

    @Test func cycleSizeUndoRedoAndRefusal() throws {
        let initial = HomeLayout(placements: [
            .init(kind: .timer, size: .small, slot: .init(page: 0, column: 0, row: 0)),
            .init(kind: .allModules, size: .large, slot: .init(page: 0, column: 2, row: 0))
        ])
        let home = settings(initial)
        #expect(home.edit { $0.cyclingSize(of: .timer) } == nil)
        let medium = home.layout
        #expect(medium.placement(of: .timer)?.size == .medium)
        #expect(home.edit { $0.cyclingSize(of: .timer) } == nil)
        let large = home.layout
        #expect(large.placement(of: .timer)?.size == .large)
        #expect(home.edit { $0.cyclingSize(of: .timer) } == nil)
        let wrapped = home.layout
        #expect(wrapped.placement(of: .timer)?.size == .small)

        // Single-size widgets are a no-op and add no undo step.
        let historyAfterWrap = home.history
        #expect(home.edit { $0.cyclingSize(of: .allModules) } == nil)
        #expect(home.layout == wrapped && home.history == historyAfterWrap)

        // Each cycle is one undo step, and redo walks it back forward.
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(home.layout == large)
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(home.layout == medium)
        home.layout = try unwrap(home.history.undo(current: home.layout))
        #expect(home.layout == initial)
        home.layout = try unwrap(home.history.redo(current: home.layout))
        #expect(home.layout == medium)

        // Refusing a size that does not fit keeps the current size and leaves history untouched.
        let full = HomeLayout(placements: [
            .init(kind: .nowPlaying, size: .large, slot: .init(page: 0, column: 0, row: 0)),
            .init(kind: .allModules, size: .large, slot: .init(page: 0, column: 2, row: 0)),
            .init(kind: .agents, size: .large, slot: .init(page: 0, column: 4, row: 0)),
            .init(kind: .shelf, size: .large, slot: .init(page: 1, column: 0, row: 0)),
            .init(kind: .notes, size: .large, slot: .init(page: 1, column: 2, row: 0)),
            .init(kind: .stopwatch, size: .large, slot: .init(page: 1, column: 4, row: 0)),
            .init(kind: .timer, size: .large, slot: .init(page: 2, column: 0, row: 0)),
            .init(kind: .aiUsage, size: .medium, slot: .init(page: 2, column: 2, row: 0)),
            .init(kind: .keepAwake, size: .medium, slot: .init(page: 2, column: 2, row: 1)),
            .init(kind: .battery, size: .medium, slot: .init(page: 2, column: 4, row: 0)),
            .init(kind: .clock, size: .small, slot: .init(page: 2, column: 4, row: 1)),
            .init(kind: .statistics, size: .small, slot: .init(page: 2, column: 5, row: 1))
        ])
        let fullHome = settings(full)
        #expect(fullHome.edit { $0.cyclingSize(of: .clock) } == .full)
        #expect(fullHome.layout == full && !fullHome.history.canUndo)
    }

    @Test func boundedEditSequencesAlwaysSaveRepairedLayouts() throws {
        // Every ordered pair from ten editor operations, then Undo twice/Redo twice.
        let edits: [(HomeLayout) -> Result<HomeLayout, HomeEditRefusal>] = [
            { $0.adding(.statistics) }, { $0.adding(.battery) },
            { $0.movingToPage(.timer, page: 2) }, { $0.nudging(.timer, by: .right) },
            { $0.resizing(.nowPlaying, to: .small) }, { .success($0.removing(.clock)) },
            { .success($0.applying(.music)) }, { .success($0.applying(.minimal)) },
            { _ in .success(.default) }, { $0.movingToPage(.timer, page: 3) }
        ]
        for first in edits { for second in edits {
            let home = settings(); var snapshots = [home.layout]
            for edit in [first, second] {
                let before = home.layout
                home.edit(edit)
                #expect(home.layout == HomeLayout.decode(home.layout.encoded()))
                if home.layout != before { snapshots.append(home.layout) }
            }
            for expected in snapshots.dropLast().reversed() {
                home.layout = try unwrap(home.history.undo(current: home.layout))
                #expect(home.layout == expected)
            }
            for expected in snapshots.dropFirst() {
                home.layout = try unwrap(home.history.redo(current: home.layout))
                #expect(home.layout == expected)
            }
        } }
    }
}
