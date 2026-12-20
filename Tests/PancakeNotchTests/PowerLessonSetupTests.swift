import Learn
import NotchCore
import Testing
@testable import PancakeNotch

@MainActor
struct PowerLessonSetupTests {
    @Test func powerPracticeHomeHasTheBatteryWidget() {
        let layout = LessonPlayer.practiceHomeLayout(for: .power)
        #expect(layout?.placements.count == 1)
        #expect(layout?.placement(of: .battery)?.size == .small)
        #expect(LessonPlayer.practiceHomeLayout(for: .home) == nil)
    }

    @Test func powerPracticeKeepsTheHouseAndGridReachable() {
        let arrangement = ModuleArrangement()
        for navigation in [NotchNavigation.tabs, .menu] {
            arrangement.navigation = navigation
            let practice = LessonPlayer.practiceArrangement(arrangement, for: .power)
            #expect(practice?.navigation == .tabsAndMenu)
            #expect(practice !== arrangement)
        }

        arrangement.navigation = .tabsAndMenu
        #expect(LessonPlayer.practiceArrangement(arrangement, for: .power) === arrangement)
    }

    @Test func lessonsWithoutHouseStepsKeepTheUsersNavigation() {
        let arrangement = ModuleArrangement()
        arrangement.navigation = .tabs
        #expect(LessonPlayer.practiceArrangement(arrangement, for: .timer) === arrangement)
    }
}
