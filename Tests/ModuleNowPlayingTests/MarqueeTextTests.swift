import AppKit
import Foundation
import QuartzCore
import Testing
@testable import ModuleNowPlaying

@MainActor
struct MarqueeTextTests {
    // MARK: - MarqueePlan state chart

    @Test func shortTextStaysStatic() {
        #expect(MarqueePlan.overflow(textWidth: 80, containerWidth: 120) == 0)
        #expect(MarqueePlan.overflow(textWidth: 120.5, containerWidth: 120) == 0) // within 1 pt tolerance
        #expect(MarqueePlan.resolve(textWidth: 80, containerWidth: 120, reduceMotion: false, isActive: true) == .staticFit)
    }

    @Test func zeroOrNegativeContainerDoesNotScroll() {
        #expect(MarqueePlan.overflow(textWidth: 200, containerWidth: 0) == 0)
        #expect(MarqueePlan.overflow(textWidth: 200, containerWidth: -10) == 0)
        #expect(MarqueePlan.fadeFraction(containerWidth: 0) == 0)
        #expect(MarqueePlan.resolve(textWidth: 200, containerWidth: 0, reduceMotion: false, isActive: true) == .staticFit)
    }

    @Test func reduceMotionKeepsOverflowingTitleStatic() {
        let state = MarqueePlan.resolve(textWidth: 260, containerWidth: 160, reduceMotion: true, isActive: true)
        #expect(state == .reducedMotion)
    }

    @Test func inactiveOverflowingTitlePauses() {
        let state = MarqueePlan.resolve(textWidth: 260, containerWidth: 160, reduceMotion: false, isActive: false)
        #expect(state == .paused)
    }

    @Test func activeOverflowingTitleBuildsValidTimeline() {
        let state = MarqueePlan.resolve(
            textWidth: 260,
            containerWidth: 160,
            reduceMotion: false,
            isActive: true,
            startPause: 1.8,
            endPause: 1.8,
            scrollSpeed: 28,
            returnSpeed: 48
        )
        guard case .scrolling(let timeline) = state else {
            Issue.record("Expected .scrolling state, got \(state)")
            return
        }
        #expect(timeline.overflow == 100)
        #expect(timeline.translationValues == [0, 0, -100, -100, 0])
        let times = timeline.keyTimes
        #expect(times.count == 5)
        #expect(times.first == 0)
        #expect(times.last == 1)
        for index in 0..<(times.count - 1) {
            #expect(times[index] < times[index + 1])
        }
        #expect(timeline.totalDuration > 3.6)
    }

    @Test func fadeFractionScalesForNarrowWidgets() {
        // Wide container caps at 12 pt.
        #expect(abs(MarqueePlan.fadeFraction(containerWidth: 240) - (12.0 / 240.0)) < 0.0001)
        // Narrow Small Home widget caps at 15% so the text stays legible.
        #expect(abs(MarqueePlan.fadeFraction(containerWidth: 60) - 0.15) < 0.0001)
    }

    // MARK: - MarqueeNSView layer behavior

    @Test func nsViewStopsAnimationsWhenOffscreenOrReducedMotion() {
        let view = MarqueeNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        let longTitle = "Everything Has Changed (feat. Ed Sheeran) (Taylor's Version)"
        let baseConfig = MarqueeConfiguration(
            text: longTitle,
            fontSize: 15,
            weight: .semibold,
            opacity: 1,
            isActive: true,
            reduceMotion: false,
            startPause: 1.8,
            endPause: 1.8
        )

        // Not attached to any window -> paused, zero CAAnimations running.
        view.update(baseConfig)
        view.layout()
        #expect(view.state == .paused)
        #expect(view.textLayer.animation(forKey: "marquee.slide") == nil)
        #expect(view.fadeMask.animation(forKey: "marquee.fade") == nil)

        // Short title fits -> staticFit, no animation.
        var shortConfig = baseConfig
        shortConfig.text = "Red"
        view.update(shortConfig)
        view.layout()
        #expect(view.state == .staticFit)
        #expect(view.textLayer.animation(forKey: "marquee.slide") == nil)

        // Long title with Reduce Motion -> reducedMotion, tail truncation, no animation.
        var reducedConfig = baseConfig
        reducedConfig.reduceMotion = true
        view.update(reducedConfig)
        view.layout()
        #expect(view.state == .reducedMotion)
        #expect(view.textLayer.truncationMode == .end)
        #expect(view.textLayer.animation(forKey: "marquee.slide") == nil)

        view.tearDown()
        #expect(view.textLayer.animation(forKey: "marquee.slide") == nil)
    }
}
