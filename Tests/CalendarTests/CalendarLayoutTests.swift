import AppKit
@testable import CalendarCore
@testable import ModuleCalendar
import Testing

@MainActor
struct CalendarLayoutTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()
    var day: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 26))! }

    func event(_ id: String, _ start: Double, _ end: Double, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: day + start * 3600, end: day + end * 3600, isAllDay: allDay)
    }

    @Test func pageCyclesAndOnlyTheRealNotchRemembers() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("unknown", forKey: "calendar.page")
        let module = CalendarModule(center: CalendarCenter(), settings: CalendarSettings(defaults: defaults))
        #expect(module.page == .upNext)
        #expect(NSImage(systemSymbolName: module.page.symbol, accessibilityDescription: nil) != nil)
        module.show(module.page.next)
        #expect(module.page == .timeline)
        #expect(NSImage(systemSymbolName: module.page.symbol, accessibilityDescription: nil) != nil)
        let practice = CalendarSnapshot.module()
        #expect(practice.page == .upNext)
        practice.show(.timeline)
        practice.show(.upNext)
        #expect(CalendarSettings(defaults: defaults).page == .timeline)
        module.show(module.page.next)
        #expect(module.page == .week)
        #expect(CalendarSettings(defaults: defaults).page == .week)
        #expect(NSImage(systemSymbolName: module.page.symbol, accessibilityDescription: nil) != nil)
        module.show(module.page.next)
        #expect(module.page == .upNext)
    }

    @Test func timelineIncludesFinishedEventsButNeverChangesTheAgenda() {
        let now = day + 12 * 3600
        let past = event("past", 8, 9), next = event("next", 19, 19.25)
        let holiday = event("holiday", 0, 24, allDay: true)
        let center = CalendarCenter(events: [event("yesterday", -1, 0), past, next, holiday, event("tomorrow", 24, 25)],
                                    calendar: calendar, now: { now })
        #expect(center.agenda == [holiday, next])
        let plan = TimelinePlan(events: center.todayEvents, now: now, calendar: calendar)
        #expect(plan.allDay == [holiday])
        #expect(plan.blocks.map(\.event) == [past, next])
        #expect(plan.span == DateInterval(start: day + 8 * 3600, end: day + 22 * 3600))
        #expect(plan.ticks(width: 560).count == 8)
        #expect(abs(560 * (plan.fraction(next.end) - plan.fraction(next.start)) - 10) < 0.001)
    }

    /// Start and end of the only event, then the hours the Timeline should show around it.
    @Test(arguments: [(19.0, 19.25, 18.125, 20.125), (9, 10, 8, 11), (6, 6.5, 5.25, 7.25),
                      (0.25, 0.5, 0, 2), (23.5, 24.5, 22, 24), (9, 14, 8, 22)])
    func theOnlyEventIsZoomedInAndCentred(_ start: Double, _ end: Double, _ from: Double, _ to: Double) {
        let only = event("only", start, end)
        let holiday = event("holiday", 0, 24, allDay: true)
        let plan = TimelinePlan(events: [holiday, only], now: day + 12 * 3600, calendar: calendar)
        #expect(plan.span == DateInterval(start: day + from * 3600, end: day + to * 3600))
        #expect(plan.isZoomed == (to - from < 14))
        let ticks = plan.ticks(width: 530)
        #expect((3...8).contains(ticks.count) && ticks.allSatisfy(plan.span.contains))
        #expect(ticks.allSatisfy { calendar.component(.minute, from: $0) % 30 == 0 })
    }

    @Test func overlapSplitsOnlyTheBusyBlocksAndReusesRowsAtExactBoundaries() {
        let events = [event("a", 7.5, 9), event("b", 9, 11), event("c", 10, 12),
                      event("d", 10, 11), event("e", 10, 10.25), event("f", 11, 12), event("g", 12, 22.1)]
        let plan = TimelinePlan(events: events, now: day, calendar: calendar)
        #expect(plan.blocks.map(\.id) == ["a", "b", "c", "f", "g"])
        #expect(plan.blocks.map(\.row) == [nil, 0, 1, 0, nil])
        #expect(plan.overflow == 2)
        #expect(plan.span == DateInterval(start: day + 7 * 3600, end: day + 23 * 3600))
        #expect(TimelinePlan(events: events, now: day + 11 * 3600, calendar: calendar).overflow == 0)
    }

    @Test(arguments: [(3, 8, 23), (11, 1, 25)])
    func timelineClipsOvernightEventsOnClockChangeDays(month: Int, date: Int, hours: Int) throws {
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: date)))
        let overnight = CalendarEvent(id: "trip", title: "Trip", start: midnight - 60, end: midnight + 26 * 3600)
        let plan = TimelinePlan(events: [overnight], now: midnight + 40000, calendar: calendar)
        #expect(plan.span.duration == Double(hours * 3600))
        #expect(plan.fraction(overnight.start) == 0 && plan.fraction(overnight.end) == 1)
        let empty = TimelinePlan(events: [], now: midnight, calendar: calendar)
        #expect(calendar.component(.hour, from: empty.span.start) == 8)
        #expect(calendar.component(.hour, from: empty.span.end) == 22)
    }
}
