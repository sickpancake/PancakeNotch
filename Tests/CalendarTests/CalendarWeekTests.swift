@testable import CalendarCore
import Foundation
@testable import ModuleCalendar
import Testing

extension CalendarLayoutTests {
    @Test func weekDropsFinishedEventsAndClipsMultiDayEventsAtMidnight() throws {
        let clock = CalendarCenterTests.Clock()
        clock.now = day + 12 * 3600
        let current = event("current", 11, 13)
        let late = event("late", 23, 26)
        let holiday = event("holiday", 0, 48, allDay: true)
        let last = event("last", 165, 166)
        var declined = event("no", 50, 52)
        declined.isDeclined = true
        let center = CalendarCenter(events: [late, current, holiday, last, declined, event("past", 7, 11), event("later", 168, 169)],
                                    calendar: calendar, now: { clock.now })
        let module = CalendarModule(center: center)
        #expect(center.week == nil)
        module.show(.week)
        let days = try #require(center.week)
        #expect(days.count == 7)
        #expect(days[0].events == [current, late, holiday])
        #expect(days[1].events == [late, holiday])
        #expect(days[2].events.isEmpty && days[6].events == [last])
        #expect(calendar.component(.year, from: days[6].id) == 2027)
        module.selectedDay = days[1].id
        clock.advance(60)
        center.refresh()
        #expect(center.week?.first?.events == [late, holiday])
        module.notchDidClose()
        #expect(center.week == nil)
        module.notchDidOpen()
        #expect(module.page == .week && module.selectedDay == nil)
        #expect(center.week?.first?.id == day)
    }

    @Test func openingALaterCallAheadOfTimeKeepsItsReminder() throws {
        let clock = CalendarCenterTests.Clock()
        clock.now = day + 12 * 3600
        var call = event("call", 35, 36)
        call.link = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])
        let center = CalendarCenter(isPractice: true, calendar: calendar, now: { clock.now })
        center.showWeek(for: center)
        center.setEvents([call], dayLimit: day + 86400)
        center.join(call)
        #expect(center.joined.isEmpty)
        clock.now = call.start - 300
        center.setEvents([call], dayLimit: day + 2 * 86400)
        #expect(center.phase == .soon(call))
        center.join(call)
        #expect(center.joined == [call.id] && center.phase == .idle)
    }

    @Test func weekIsFetchedOnlyWhileVisibleAndCannotLeakIntoToday() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CalendarSettings(defaults: defaults)
        settings.isEnabled = true
        let source = CalendarCenterTests.Source()
        source.access = .fullAccess
        let now = day + 12 * 3600
        let center = CalendarCenter(calendar: calendar, now: { now })
        let module = CalendarModule(center: center, settings: settings)
        let today = event("today", 13, 14)
        var call = event("call", 35, 36)
        call.link = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])
        source.saved = [call, today]
        center.notifications = NotificationCenter()
        center.start(settings: settings, source: source)
        defer { center.stop() }
        await center.loading?.value
        #expect(source.dates.last?.end == day + 86400 + CalendarCenter.leadTime)
        module.show(.timeline)
        #expect(source.dates.count == 1 && center.week == nil)
        module.show(.week)
        await center.loading?.value
        #expect(source.dates.last == DateInterval(start: day, duration: 7 * 86400))
        #expect(center.week?[1].events == [call])
        #expect(center.agenda == [today] && center.todayEvents == [today] && center.phase == .idle)
        module.show(.upNext)
        #expect(center.week == nil)
        var opened: [URL] = []
        center.openURL = { opened.append($0); return true }
        center.join(call)
        #expect(opened.isEmpty)
        module.show(.week)
        module.notchDidClose()
        await center.loading?.value
        #expect(center.week == nil && center.agenda == [today])
        #expect(source.dates.last?.end == day + 86400 + CalendarCenter.leadTime)
        module.notchDidOpen()
        await center.loading?.value
        center.join(call)
        let link = try #require(call.link)
        #expect(opened == [link.url] && center.joined.isEmpty)
        settings.hiddenIDs = ["work"]
        center.reload()
        await center.loading?.value
        #expect(center.week?.allSatisfy { $0.events.isEmpty } == true)
        source.access = .denied
        center.reload()
        #expect(center.week == nil && !center.isConnected)
    }

    @Test(arguments: [(3, 8, 23), (11, 1, 25)])
    func localWeekUsesCalendarDaysAcrossClockChanges(month: Int, date: Int, hours: Int) throws {
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: date)))
        let tomorrow = midnight + Double(hours * 3600)
        let event = CalendarEvent(id: "call", title: "Call", start: tomorrow, end: tomorrow + 900)
        let center = CalendarCenter(events: [event], calendar: calendar, now: { midnight })
        center.showWeek(for: center)
        let days = try #require(center.week)
        #expect(days.count == 7 && days[0].events.isEmpty)
        #expect(days[1].id == tomorrow && days[1].events == [event])
        #expect(days.allSatisfy { calendar.component(.hour, from: $0.id) == 0 })
    }

    @Test func practiceWeekHasSampleDaysWithoutChangingTheLesson() throws {
        let now = day + 10 * 3600
        let center = CalendarCenter.practice(now: { now })
        let agenda = center.agenda
        center.showWeek(for: center)
        let week = try #require(center.week)
        #expect(week.dropFirst().contains { !$0.events.isEmpty })
        #expect(week.dropFirst().contains { $0.events.isEmpty })
        #expect(center.agenda == agenda)
    }

    @Test func livePreviewClosingLeavesTheRealWeekOpen() throws {
        let center = CalendarCenter.practice()
        let notch = CalendarModule(center: center)
        let preview = CalendarModule(center: center, presents: false)
        notch.show(.week)
        notch.selectedDay = try #require(center.week?[1].id)
        preview.show(.week)
        preview.notchDidOpen()
        preview.notchDidClose()
        preview.attach(to: nil)
        #expect(try #require(center.week?[1].id) == notch.selectedDay)
        notch.show(.upNext)
        #expect(center.week == nil)
    }
}
