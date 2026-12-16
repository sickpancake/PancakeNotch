import AppKit
import Foundation
import NotchCore
import SwiftUI
import Testing
@testable import KeepAwakeCore
@testable import ModuleKeepAwake

/// The real Keep Awake module in the spots beside the notch, as Help ("What shows beside the notch") and the
/// Modules page describe it: it takes the first spot ahead of better-ranked modules, gives it up when off, and
/// steps aside for something waiting for you while the second spot is taken (ADR-0011's ear rules).
@MainActor
struct KeepAwakeEarTests {
    /// A module with an ear that the test switches on and off.
    final class StandIn: NotchModule {
        let moduleID: String
        var isActive = false
        var waitsForYou = false
        var earPlacement: CompactEarPlacement = .byRank
        init(_ id: String) { moduleID = id }
        var title: String { moduleID }
        var symbol: String { "circle" }
        var menuStatus: String? { nil }
        func attach(to notch: NotchViewModel?) {}
        func expandedView(layout: NotchLayout) -> AnyView { AnyView(EmptyView()) }
        var earConfiguration: CompactEarConfiguration? { CompactEarConfiguration(placement: earPlacement) }
        func compactEars(layout: NotchLayout) -> CompactEars? { CompactEars(main: AnyView(EmptyView())) }
        func peekView(layout: NotchLayout) -> AnyView? { nil }
    }

    let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
    let clock = TestClock()
    let center: KeepAwakeCenter
    let keepAwake: KeepAwakeModule
    let notch: NotchViewModel

    init() {
        let name = "KeepAwakeEar-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let clock = clock
        center = KeepAwakeCenter(settings: KeepAwakeSettings(defaults: defaults), defaults: defaults,
                                 holder: PretendPowerHold(), now: { clock.now },
                                 power: { PowerState(onBattery: false, percent: 100) },
                                 bootTime: { Date(timeIntervalSinceReferenceDate: 899_000_000) })
        keepAwake = KeepAwakeModule(center: center)
        notch = NotchViewModel(layout: layout, isMissionControlActive: { false })
    }

    /// Ranks the stand-ins first and Keep Awake last.
    func show(_ others: [StandIn]) {
        notch.modules = others + [keepAwake]
        notch.arrangement.order = others.map(\.moduleID) + [keepAwake.moduleID]
    }

    @Test func itAsksForTheFirstSpotUnderTheIDTheModulesPageUses() {
        #expect(keepAwake.earConfiguration?.placement == .first)
        // The Modules page's spot labels and picture look for this ID.
        #expect(keepAwake.moduleID == "keepAwake")
    }

    @Test func onItTakesTheFirstSpotAheadOfABetterRankedModule() {
        let music = StandIn("music")
        music.isActive = true
        show([music])
        center.turnOn(.untilStopped)
        #expect(keepAwake.isActive)
        var ears = notch.ears(layout: layout)
        #expect(ears.left?.id == "keepAwake.main")
        #expect(ears.right?.id == "music.main")
        notch.arrangement.swapsEarSides = true
        ears = notch.ears(layout: layout)
        #expect(ears.left?.id == "music.main")
        #expect(ears.right?.id == "keepAwake.main")
    }

    @Test func offItGivesTheSpotBack() {
        let music = StandIn("music")
        music.isActive = true
        show([music])
        center.turnOn(.untilStopped)
        center.turnOff()
        #expect(!keepAwake.isActive)
        let ears = notch.ears(layout: layout)
        #expect(ears.left?.id == "music.main")
        #expect(ears.right == nil)
    }

    @Test func somethingWaitingForYouBorrowsTheFirstSpotWhileTheSecondIsTaken() {
        let timer = StandIn("timer"), agent = StandIn("agent")
        timer.isActive = true; timer.earPlacement = .second
        agent.isActive = true
        show([timer, agent])
        center.turnOn(.untilStopped)
        var ears = notch.ears(layout: layout)
        #expect(ears.left?.id == "keepAwake.main")
        #expect(ears.right?.id == "timer.main")
        agent.waitsForYou = true
        ears = notch.ears(layout: layout)
        #expect(ears.left?.id == "agent.main")
        #expect(ears.right?.id == "timer.main")
        agent.waitsForYou = false
        ears = notch.ears(layout: layout)
        #expect(ears.left?.id == "keepAwake.main")
    }

    @Test func earLeftFormatsMinutesAndHoursCompactly() {
        #expect(KeepAwakeText.earLeft(0) == "1m")
        #expect(KeepAwakeText.earLeft(1) == "1m")
        #expect(KeepAwakeText.earLeft(60) == "1m")
        #expect(KeepAwakeText.earLeft(61) == "2m")
        #expect(KeepAwakeText.earLeft(25 * 60) == "25m")
        #expect(KeepAwakeText.earLeft(25 * 60 + 0.001) == "25m")
        #expect(KeepAwakeText.earLeft(59 * 60) == "59m")
        #expect(KeepAwakeText.earLeft(59 * 60 + 1) == "1h")
        #expect(KeepAwakeText.earLeft(60 * 60) == "1h")
        #expect(KeepAwakeText.earLeft(89 * 60) == "1h")
        #expect(KeepAwakeText.earLeft(90 * 60) == "2h")
        #expect(KeepAwakeText.earLeft(4 * 3600) == "4h")
        #expect(KeepAwakeText.earLeft(24 * 3600) == "24h")
    }

    @Test func earTimeTextShowsForTimedSessionOnly() {
        #expect(KeepAwakeEar.timeText(for: center, at: clock.now) == nil)
        center.setWork(agents: true, converting: false)
        #expect(KeepAwakeEar.timeText(for: center, at: clock.now) == nil)
        center.turnOn(.untilStopped)
        #expect(KeepAwakeEar.timeText(for: center, at: clock.now) == nil)
        center.turnOn(.timed(25 * 60))
        #expect(KeepAwakeEar.timeText(for: center, at: clock.now) == "25m")
        clock.advance(5 * 60)
        #expect(KeepAwakeEar.timeText(for: center, at: clock.now) == "20m")
        center.turnOff()
        #expect(KeepAwakeEar.timeText(for: center, at: clock.now) == nil)
    }

    @Test func earTicksOnlyWhileCompactOnScreenAwakeAndTimed() {
        let compactNotch = NotchViewModel(layout: layout, state: .compact, isMissionControlActive: { false })
        compactNotch.isOnScreen = true
        compactNotch.modules = [keepAwake]

        #expect(!keepAwake.earTicks)
        center.turnOn(.untilStopped)
        #expect(!keepAwake.earTicks)
        center.turnOn(.timed(25 * 60))
        compactNotch.activityChanged()
        #expect(keepAwake.earTicks)

        compactNotch.open()
        #expect(!keepAwake.earTicks)
        compactNotch.close()
        #expect(compactNotch.state == .compact)
        #expect(keepAwake.earTicks)

        compactNotch.isOnScreen = false
        #expect(!keepAwake.earTicks)
        compactNotch.isOnScreen = true
        keepAwake.isSnapshot = true
        #expect(!keepAwake.earTicks)

        // Closed notch never ticks.
        keepAwake.isSnapshot = false
        center.turnOff()
        compactNotch.activityChanged()
        #expect(compactNotch.state == .closed)
        #expect(!keepAwake.earTicks)
    }

    @Test func timedEarShowsTextWhenWideAndDialOnlyWhenNarrow() {
        keepAwake.isSnapshot = true
        let height = layout.geometry.compactHeight
        let wide = layout.compactEarWidth
        let narrow = layout.compactEarWidth - NotchLayout.earCountWidth

        center.turnOn(.timed(25 * 60))
        let wideTimed = inkWidth(of: KeepAwakeEar(module: keepAwake, width: wide, height: height))
        let narrowTimed = inkWidth(of: KeepAwakeEar(module: keepAwake, width: narrow, height: height))
        let dialOnly = inkWidth(of: KeepAwakeDial(module: keepAwake, size: 17, lineWidth: 1.5, cupScale: 0.46)
            .frame(width: wide, height: height))

        // Wide timed ear renders dial + "25m" text, noticeably wider than the 17 pt dial alone.
        #expect(wideTimed > dialOnly + 10)
        // Narrow/shared ear falls back to the 17 pt dial alone (no text).
        #expect(abs(narrowTimed - dialOnly) <= 2)

        // Untimed session renders only the cup icon even in a wide ear.
        center.turnOn(.untilStopped)
        let wideUntimed = inkWidth(of: KeepAwakeEar(module: keepAwake, width: wide, height: height))
        #expect(wideUntimed <= dialOnly)
    }

    /// Horizontal span (in points) of visible pixels rendered by `view` at 1x scale.
    private func inkWidth<V: View>(of view: V) -> Int {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage,
              let data = image.dataProvider?.data as Data? else { return 0 }
        let width = image.width, height = image.height
        let bytesPerRow = image.bytesPerRow
        let bytesPerPixel = image.bitsPerPixel / 8
        var minX = width, maxX = -1
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * bytesPerPixel
                guard offset + bytesPerPixel <= data.count else { continue }
                let alpha = data[offset + bytesPerPixel - 1]
                if alpha > 20 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                }
            }
        }
        return maxX >= minX ? maxX - minX + 1 : 0
    }
}
