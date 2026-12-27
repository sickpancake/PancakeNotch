@testable import CalendarCore
import Foundation
@testable import PancakeNotch
import Testing

@MainActor
struct CalendarEventFormTests {
    @Test func startDefaultsToTodayEvenJustBeforeMidnight() throws {
        let calendar = Calendar.current
        let day = try #require(calendar.dateInterval(of: .day, for: Date()))
        #expect(CalendarEventForm.defaultStart(now: day.start + 17) == day.start + 600)
        #expect(CalendarEventForm.defaultStart(now: day.end - 10) == day.end - 60)
    }

    @Test func aDraftNeverMovesToAnotherCalendarByItself() {
        let home = CalendarChoice(id: "home", name: "Home", writable: true)
        let work = CalendarChoice(id: "work", name: "Work", writable: true)
        #expect(CalendarEventForm.target(selected: nil, choices: [home, work], hidden: ["home"]) == "work")
        #expect(CalendarEventForm.target(selected: nil, choices: [home], hidden: ["home"]) == "home")
        #expect(CalendarEventForm.target(selected: "work", choices: [home, work], hidden: ["work"]) == "work")
        #expect(CalendarEventForm.target(selected: "work", choices: [home], hidden: []) == nil)
    }
}
