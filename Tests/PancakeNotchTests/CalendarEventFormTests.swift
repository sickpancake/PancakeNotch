@testable import CalendarCore
@testable import PancakeNotch
import Testing

@MainActor
struct CalendarEventFormTests {
    @Test func aDraftNeverMovesToAnotherCalendarByItself() {
        let home = CalendarChoice(id: "home", name: "Home", writable: true)
        let work = CalendarChoice(id: "work", name: "Work", writable: true)
        #expect(CalendarEventForm.target(selected: nil, choices: [home, work], hidden: ["home"]) == "work")
        #expect(CalendarEventForm.target(selected: nil, choices: [home], hidden: ["home"]) == "home")
        #expect(CalendarEventForm.target(selected: "work", choices: [home, work], hidden: ["work"]) == "work")
        #expect(CalendarEventForm.target(selected: "work", choices: [home], hidden: []) == nil)
    }
}
