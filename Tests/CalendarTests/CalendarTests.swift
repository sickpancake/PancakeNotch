@testable import CalendarCore
import Foundation
import NotchCore
import Testing
@testable import ModuleCalendar

@MainActor
struct CalendarCenterTests {
    final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func advance(_ minutes: Double) { now += minutes * 60 }
    }

    let clock = Clock()

    func event(_ id: String, in minutes: Double, for length: Double = 30, link: Bool = true, allDay: Bool = false,
               declined: Bool = false) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: clock.now + minutes * 60, end: clock.now + (minutes + length) * 60, isAllDay: allDay,
                      link: link ? MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]) : nil, isDeclined: declined)
    }

    func center(_ events: [CalendarEvent]) -> CalendarCenter {
        CalendarCenter(events: events, isPractice: true, now: { [clock] in clock.now })
    }

    /// Every step of the chart: idle → soon → imminent → waiting → idle (gave up), with the minutes beside it.
    @Test func walksThroughThePhases() {
        let call = event("call", in: 12)
        let center = center([call])
        #expect(center.phase == .idle)
        #expect(center.minutesLeft == nil)
        clock.advance(2)
        center.refresh()
        #expect(center.phase == .soon(call))
        #expect(center.minutesLeft == 10)
        clock.advance(0.5)
        center.refresh()
        #expect(center.minutesLeft == 10)
        clock.advance(8.5)
        center.refresh()
        #expect(center.phase == .imminent(call))
        #expect(center.minutesLeft == 1)
        clock.advance(1)
        center.refresh()
        #expect(center.phase == .waiting(call))
        #expect(center.minutesLeft == nil)
        clock.advance(5)
        center.refresh()
        #expect(center.phase == .idle)
        #expect(center.agenda == [call])
        clock.advance(25)
        center.refresh()
        #expect(center.agenda.isEmpty)
    }

    @Test func joiningStopsTheCountdownAndTheWait() {
        let call = event("call", in: 5)
        let center = center([call])
        center.join(call)
        #expect(center.phase == .idle)
        #expect(center.joined == ["call"])
        clock.advance(6)
        center.refresh()
        #expect(center.phase == .idle)
    }

    /// Only a practice copy can be joined: nothing real is ever marked or opened.
    @Test func joinDoesNothingOutsidePractice() {
        let call = event("call", in: 5)
        let center = CalendarCenter(events: [call], now: { [clock] in clock.now })
        center.join(call)
        #expect(center.joined.isEmpty)
        #expect(center.phase == .soon(call))
    }

    @Test func notNowStopsTheWaitButKeepsTheEvent() {
        let call = event("call", in: -1)
        let center = center([call])
        #expect(center.phase == .waiting(call))
        center.dismiss(call)
        #expect(center.phase == .idle)
        #expect(center.agenda == [call])
        #expect(center.joined.isEmpty)
    }

    /// A call that waits comes before the next one's countdown; one without a link never waits.
    @Test func waitingComesFirst() {
        let late = event("late", in: -2), next = event("next", in: 4), room = event("room", in: -1, link: false)
        let center = center([next, late])
        #expect(center.phase == .waiting(late))
        center.dismiss(late)
        #expect(center.phase == .soon(next))
        #expect(self.center([room]).phase == .idle)
    }

    @Test func allDayAndDeclinedNeverCountDown() {
        let allDay = event("holiday", in: 5, allDay: true), declined = event("no", in: 5, declined: true)
        let center = center([allDay, declined])
        #expect(center.phase == .idle)
        #expect(center.agenda == [allDay])
        #expect(center.nextEvent == nil)
    }

    /// The real center shows only today's events; a practice copy shows them all.
    @Test func tomorrowIsLeftOffTheAgenda() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = event("today", in: 30), tomorrow = event("tomorrow", in: 24 * 60)
        let center = CalendarCenter(events: [tomorrow, today], calendar: calendar, now: { [clock] in clock.now })
        #expect(center.agenda == [today])
        #expect(self.center([tomorrow, today]).agenda == [today, tomorrow])
    }

    /// It sleeps until exactly the next thing that changes: ten minutes before, each minute, the start,
    /// giving up, the end.
    @Test func nextChange() {
        let call = event("call", in: 12)
        let now = clock.now
        func next(after minutes: Double) -> Double? {
            CalendarCenter.nextChange([call], dayEnd: nil, after: now + minutes * 60).map { $0.timeIntervalSince(now) / 60 }
        }
        #expect(next(after: 0) == 2)
        #expect(next(after: 2) == 3)
        #expect(next(after: 11.5) == 12)
        #expect(next(after: 12) == 17)
        #expect(next(after: 17) == 42)
        #expect(next(after: 42) == nil)
    }

    @Test func emptyCenterIsNotConnected() {
        #expect(!CalendarCenter().isConnected)
        #expect(CalendarCenter.practice().isConnected)
    }
}

struct MeetingLinkTests {
    @Test(arguments: [
        ("https://zoom.us/j/1234567890?pwd=abc", MeetingLink.Provider.zoom),
        ("Join: https://acme.zoom.us/my/alex.", .zoom),
        ("https://meet.google.com/abc-defg-hij", .meet),
        ("https://teams.microsoft.com/l/meetup-join/19%3ameeting_x/0", .teams),
        ("https://teams.live.com/meet/9312345678", .teams),
        ("https://facetime.apple.com/join#v=1&p=abc", .faceTime),
        ("https://acme.webex.com/meet/alex", .webex),
    ])
    func finds(_ text: String, _ provider: MeetingLink.Provider) {
        #expect(MeetingLink.find(in: [text])?.provider == provider)
    }

    @Test(arguments: [
        "https://zoom.us/pricing", "http://zoom.us/j/123", "https://zoom.us.evil.example/j/123", "https://notzoom.us/j/123",
        "https://meet.google.com/", "https://example.com/meet.google.com/abc", "Room 4", "",
    ])
    func ignores(_ text: String) {
        #expect(MeetingLink.find(in: [text]) == nil)
    }

    /// The link field comes before the location, and the location before the notes.
    @Test func takesTheFirstTextWithACall() {
        let link = MeetingLink.find(in: [nil, "Room 4", "Dial in https://zoom.us/j/1 or https://meet.google.com/abc-defg-hij"])
        #expect(link?.provider == .zoom)
    }
}

@MainActor
struct CalendarModuleTests {
    @Test func earFollowsThePhase() {
        let quiet = CalendarSnapshot.module(after: 45)
        #expect(!quiet.isActive)
        #expect(!quiet.waitsForYou)
        #expect(quiet.menuStatus == nil)
        let soon = CalendarSnapshot.module()
        #expect(soon.isActive)
        #expect(!soon.waitsForYou)
        #expect(soon.peekView(layout: NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))) == nil)
        let minute = CalendarSnapshot.module(after: 1.5)
        #expect(minute.peekView(layout: NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))) != nil)
        let started = CalendarSnapshot.module(after: 3)
        #expect(started.isActive)
        #expect(started.waitsForYou)
        #expect(started.wantsFocus)
        started.center.join(started.center.agenda[0])
        #expect(!started.isActive)
    }

    /// The declaration the ear allocator reads matches what the module hands back.
    @Test func earDeclarationMatchesItsViews() {
        let module = CalendarSnapshot.module()
        let ears = module.compactEars(layout: NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982))))
        #expect(module.earConfiguration == CompactEarConfiguration())
        #expect(ears != nil && ears?.extra == nil)
    }

    @Test func widgetsOnlyForItsKinds() {
        let module = CalendarSnapshot.module()
        let context = HomeWidgetContext(size: CGSize(width: 180, height: 60), isLive: false, isSnapshot: true)
        #expect(module.homeWidget(.nextEvent, size: .small, context: context) != nil)
        #expect(module.homeWidget(.agenda, size: .large, context: context) != nil)
        #expect(module.homeWidget(.notes, size: .small, context: context) == nil)
        #expect(HomeWidgetKind.kinds(forModule: "calendar") == [.nextEvent, .agenda])
    }
}
