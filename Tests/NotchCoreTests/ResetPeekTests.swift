import AppKit
import SwiftUI
import Testing
@testable import NotchCore

@MainActor
private final class ResetTestStrip: NotchModule {
    var isActive = false
    var holdsOpen = false
    var summary = "Reset finished"
    let moduleID: String
    var onAttach: ((NotchViewModel) -> Void)?
    init(_ id: String) { moduleID = id }
    func attach(to notch: NotchViewModel?) { if let notch { onAttach?(notch) } }
    func expandedView(layout: NotchLayout) -> AnyView { AnyView(Text("Test")) }
    func peekView(layout: NotchLayout) -> AnyView? { AnyView(Text("Reset")) }
    var peekSummary: String? { summary }
}

@MainActor
struct ResetPeekTests {
    func model(missionControl: @escaping @MainActor () -> Bool = { false }) -> NotchViewModel {
        NotchViewModel(layout: NotchLayout(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982))),
                       pointerLocation: { CGPoint(x: 5, y: 5) },
                       isMissionControlActive: missionControl)
    }

    @Test func aResetWaitsBehindAnAgentAlert() {
        let notch = model()
        let agent = ResetTestStrip("agents"), reset = ResetTestStrip("aiUsage")
        notch.modules = [agent, reset]
        #expect(notch.peek(agent, for: .seconds(10)))
        #expect(!notch.peek(reset, for: .seconds(4), waitingForOtherPeeks: true))
        #expect(notch.peekModuleID == "agents")
        notch.reset()
        #expect(notch.peek(reset, for: .seconds(4), waitingForOtherPeeks: true))
        notch.reset()
    }

    @Test func missionControlAndMissingWindowNeverConsumeANotice() {
        var missionControl = true
        let notch = model { missionControl }
        let reset = ResetTestStrip("aiUsage")
        notch.module = reset
        #expect(!notch.peek(reset, for: .seconds(4), revealOverFullScreen: true))
        missionControl = false
        notch.automaticPeeksAvailable = false
        #expect(!notch.peek(reset, for: .seconds(4), revealOverFullScreen: true))
        notch.automaticPeeksAvailable = true
        notch.open()
        #expect(!notch.peek(reset, for: .seconds(4), revealOverFullScreen: true))
        notch.close()
        #expect(notch.peek(reset, for: .seconds(4), revealOverFullScreen: true))
        notch.reset()
    }

    @Test func fullScreenStripSurvivesFitThenHidesAfterItsTimeout() async throws {
        let controller = NotchWindowController()
        controller.update(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982)))
        let reset = ResetTestStrip("aiUsage")
        controller.modules = [reset]
        controller.isHiddenForFullScreen = true
        let notch = try #require(controller.model)
        #expect(!notch.peek(reset, for: .milliseconds(50)))
        #expect(notch.peek(reset, for: .milliseconds(50), revealOverFullScreen: true))
        #expect(controller.isShowing)
        notch.fitWindow?(notch.state)
        #expect(controller.isShowing)
        try await settle(.seconds(2)) { !controller.isShowing }
        #expect(!controller.isShowing)
        #expect(!notch.layout.isPeeking)
        #expect(notch.peekModuleID == nil)
        #expect(notch.peekHistory.map(\.moduleID) == ["aiUsage"])
        controller.isEnabled = false
        #expect(notch.peekHistory.isEmpty)
    }

    @Test func aHiddenVirtualNotchKeepsMissedPeeksThroughTheNextDisplayUpdate() async throws {
        let controller = NotchWindowController(isMissionControlActive: { false })
        defer { controller.isEnabled = false }
        controller.virtualVisibility = .hover
        let geometry = NotchGeometry.simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982))
        controller.update(geometry: geometry)
        let strip = ResetTestStrip("agents")
        controller.modules = [strip]
        let notch = try #require(controller.model)
        try #require(notch.peek(strip, for: .milliseconds(50)))
        #expect(controller.isShowing)
        // SwiftUI's completion on an off-screen panel can be starved for seconds by the parallel suite.
        try await settle(.milliseconds(100), within: .seconds(30)) { !controller.isShowing }
        #expect(!controller.isShowing)
        notch.open(preferringHome: true)
        #expect(notch.layout.showsMissedPeekStrip)
        controller.update(geometry: geometry)
        #expect(notch.layout.showsMissedPeekStrip)
        #expect(notch.peekHistory.map(\.moduleID) == ["agents"])
    }

    @Test func laterActivityDoesNotLeaveTheStripBusyForever() async throws {
        let notch = model()
        let strip = ResetTestStrip("aiUsage")
        notch.module = strip
        #expect(notch.peek(strip, for: .milliseconds(30)))
        for _ in 0..<100 where notch.layout.isPeeking { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!notch.layout.isPeeking)
        // A limit changes while the strip is sliding away: this starts a different state transition.
        strip.isActive = true
        notch.activityChanged()
        try await settle(.seconds(2)) { notch.peekModuleID == nil }
        #expect(notch.peekModuleID == nil)
        notch.reset()
    }

    @Test func aResetReadyDuringInitialAttachHasRoomInTheNewWindow() throws {
        let existingWindows = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        let controller = NotchWindowController()
        let strip = ResetTestStrip("aiUsage")
        defer { strip.onAttach = nil }
        strip.onAttach = { notch in
            #expect(notch.peek(strip, for: .seconds(10), revealOverFullScreen: true))
        }
        controller.modules = [strip]
        controller.isHiddenForFullScreen = true
        controller.update(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982)))
        let notch = try #require(controller.model)
        let window = try #require(NSApplication.shared.windows.first { $0 is NotchPanel && !existingWindows.contains(ObjectIdentifier($0)) })
        #expect(notch.peekModuleID == "aiUsage")
        #expect(controller.isShowing)
        let expected = notch.layout.windowFrame(for: notch.state)
        #expect(window.frame.height >= expected.height)
        #expect(abs(window.frame.maxY - expected.maxY) <= 1)
        #expect(abs(window.frame.midX - expected.midX) <= 1)
        notch.reset()
        controller.isEnabled = false
    }

    @Test func aStripThatTimesOutWhileClosedIsRecordedNewestFirst() async throws {
        let notch = model()
        let timer = ResetTestStrip("timer"), music = ResetTestStrip("nowPlaying")
        notch.modules = [timer, music]
        #expect(notch.peek(timer, for: .milliseconds(5)))
        try await settle(.milliseconds(30)) { notch.peekHistory.count == 1 }
        #expect(notch.peek(music, for: .milliseconds(5)))
        try await settle(.milliseconds(30)) { notch.peekHistory.count == 2 }
        #expect(notch.peekHistory.map(\.moduleID) == ["nowPlaying", "timer"])
        notch.modules = [timer]
        #expect(notch.peekHistory.map(\.moduleID) == ["timer"])
        notch.modules = []
        #expect(notch.peekHistory.isEmpty)
        notch.reset()
    }

    @Test func openingForAStripDoesNotRecordIt() async throws {
        let notch = model()
        let strip = ResetTestStrip("timer")
        notch.module = strip
        #expect(notch.peek(strip, for: .seconds(10)))
        notch.open(focusing: strip.moduleID)
        #expect(notch.state == .expanded)
        #expect(notch.peekHistory.isEmpty)
        notch.close()
        try await settle(.milliseconds(30)) { notch.state != .expanded }
        notch.reset()
    }

    @Test func anExpandedNotchNeverStartsOrRecordsAStrip() {
        let notch = model()
        let strip = ResetTestStrip("timer")
        notch.module = strip
        notch.open(focusing: strip.moduleID)
        #expect(!notch.peek(strip, for: .milliseconds(5)))
        #expect(notch.peekHistory.isEmpty)
        notch.reset()
    }

    @Test func sixStripsFromOneModuleKeepTheFiveNewest() async throws {
        let notch = model()
        let strip = ResetTestStrip("timer")
        notch.module = strip
        for round in 0..<6 {
            strip.summary = "Finished \(round)"
            #expect(notch.peek(strip, for: .milliseconds(5)))
            try await settle(.milliseconds(50)) { notch.peekHistory.first?.text == "Finished \(round)" }
        }
        #expect(notch.peekHistory.map(\.text) == ["Finished 5", "Finished 4", "Finished 3", "Finished 2", "Finished 1"])
        notch.reset()
        #expect(notch.peekHistory.isEmpty)
    }

    @Test func replacingAStripRecordsTheOutgoingTextOnce() async throws {
        let notch = model()
        let strip = ResetTestStrip("timer")
        notch.module = strip
        strip.summary = "First finished"
        #expect(notch.peek(strip, for: .seconds(10)))
        strip.summary = "Second finished"
        #expect(notch.peek(strip, for: .milliseconds(5)))
        try await settle(.milliseconds(30)) { notch.peekHistory.count == 2 }
        #expect(notch.peekHistory.map(\.text) == ["Second finished", "First finished"])
        notch.reset()
    }

    @Test func openingShowsTheBottomStripUntilClosingClearsIt() async throws {
        let notch = model()
        let strip = ResetTestStrip("timer")
        notch.module = strip
        #expect(notch.peek(strip, for: .milliseconds(5)))
        try await settle(.milliseconds(30)) { notch.peekHistory.count == 1 }
        notch.open(preferringHome: true)
        #expect(notch.state == .expanded)
        #expect(notch.showsHome)
        #expect(notch.layout.panelHeight == .regular)
        #expect(notch.layout.showsMissedPeekStrip)
        let record = try #require(notch.peekHistory.first)
        notch.missedPeekShown(record)
        notch.openMissedPeek(record)
        #expect(!notch.showsHome)
        #expect(notch.layout.showsMissedPeekStrip)
        #expect(notch.peekHistory.count == 1)
        notch.close()
        try await settle(.milliseconds(30)) { notch.state != .expanded }
        #expect(!notch.layout.showsMissedPeekStrip)
        #expect(notch.peekHistory.isEmpty)

        // The foot can come back for the next time away.
        #expect(notch.peek(strip, for: .milliseconds(5)))
        try await settle(.milliseconds(30)) { notch.peekHistory.count == 1 }
        notch.open(preferringHome: true)
        #expect(notch.layout.panelHeight == .regular)
        #expect(notch.layout.showsMissedPeekStrip)
        notch.reset()
    }

    @Test func closingForgetsOnlyTheEntriesThatAppeared() {
        let notch = model()
        notch.module = ResetTestStrip("timer")
        let records = (1...5).map { PeekRecord(moduleID: "timer", text: "Timer \($0)", endedAt: .now) }
        notch.setPeekHistoryForSnapshot(records)
        notch.open()
        notch.missedPeekShown(records[0])
        notch.close()
        #expect(notch.peekHistory == Array(records.dropFirst()))
        notch.open()
        #expect(notch.layout.showsMissedPeekStrip)
        for record in records.dropFirst() { notch.missedPeekShown(record) }
        notch.close()
        #expect(notch.peekHistory.isEmpty)
    }

    @Test func missedPeekCannotDismissAHeldModule() {
        let notch = model()
        let shelf = ResetTestStrip("shelf"), timer = ResetTestStrip("timer")
        notch.modules = [shelf, timer]
        let record = PeekRecord(moduleID: "timer", text: "Done", endedAt: .now)
        notch.setPeekHistoryForSnapshot([record])
        notch.open(focusing: shelf.moduleID)
        shelf.holdsOpen = true
        notch.openMissedPeek(record)
        #expect(notch.selectedModule === shelf)
        shelf.holdsOpen = false
        notch.openMissedPeek(record)
        #expect(notch.selectedModule === timer)
        notch.reset()
    }

    @Test func suppressionAndDisplayRemovalBlockReveal() throws {
        let controller = NotchWindowController()
        controller.update(geometry: .simulated(in: CGRect(x: -30_000, y: -30_000, width: 1512, height: 982)))
        let reset = ResetTestStrip("aiUsage")
        controller.modules = [reset]
        let notch = try #require(controller.model)
        controller.isSuppressed = true
        #expect(!notch.peek(reset, for: .seconds(4), revealOverFullScreen: true))
        controller.isSuppressed = false
        controller.update(geometry: nil)
        #expect(!notch.peek(reset, for: .seconds(4), revealOverFullScreen: true))
        #expect(!controller.isShowing)
    }
}
