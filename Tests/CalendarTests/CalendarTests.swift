import AppKit
@testable import CalendarCore
import EventKit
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

    @Test func disconnectedAgendaCannotOpenALink() {
        let call = event("call", in: 5)
        let center = CalendarCenter(events: [call], now: { [clock] in clock.now })
        center.join(call)
        #expect(center.joined.isEmpty)
        #expect(center.phase == .soon(call))
    }

    @MainActor
    final class Source: CalendarSource {
        var access = EKAuthorizationStatus.notDetermined
        var requests = 0
        var dates: [DateInterval] = []
        var saved: [CalendarEvent] = []

        func requestAccess() async throws {
            requests += 1
            access = .fullAccess
        }

        func day(_ interval: DateInterval, excluding hidden: Set<String>) async -> CalendarDay {
            dates.append(interval)
            return CalendarDay(calendars: [CalendarChoice(id: "work", name: "Work", writable: true),
                                           CalendarChoice(id: "other", name: "Read only", writable: false)],
                               events: hidden.contains("work") ? [] : saved)
        }

        func add(title: String, start: Date, end: Date, url: URL?, calendarID: String) async throws {
            saved.append(CalendarEvent(id: calendarID, title: title, start: start, end: end,
                                       link: MeetingLink.find(in: [url?.absoluteString])))
        }
    }

    @Test func liveAgendaConnectsSavesJoinsAndClears() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CalendarSettings(defaults: defaults)
        let source = Source()
        let center = CalendarCenter(now: { [clock] in clock.now })
        settings.isEnabled = true
        center.start(settings: settings, source: source)
        defer { center.stop() }
        #expect(source.requests == 0 && source.dates.isEmpty && !center.isConnected)
        await center.connect()
        await center.loading?.value
        #expect(source.requests == 1 && center.isConnected && center.agenda.isEmpty)
        let call = event("work", in: 2)
        try await center.add(title: " work ", start: call.start, end: call.end, link: call.link, calendarID: "work")
        await center.loading?.value
        #expect(source.saved == [call])
        #expect(center.phase == .soon(call))
        var opened: [URL] = []
        center.openMeeting = { opened.append($0); return false }
        center.join(call)
        #expect(center.joined.isEmpty)
        center.openMeeting = { opened.append($0); return true }
        center.join(call)
        center.join(call)
        #expect(opened == [call.link?.url, call.link?.url].compactMap { $0 })
        #expect(center.joined == ["work"] && center.phase == .idle)
        settings.hiddenIDs = ["work"]
        #expect(CalendarSettings(defaults: defaults).hiddenIDs == ["work"])
        center.reload()
        await center.loading?.value
        #expect(center.agenda.isEmpty)
        settings.hiddenIDs = []
        NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
        await center.loading?.value
        #expect(center.agenda == [call])
        source.access = .denied
        CalendarModule(center: center).notchDidOpen() // macOS may not say access went away
        #expect(center.needsSettings && !center.isConnected && center.agenda.isEmpty && center.calendars.isEmpty)
        center.join(call)
        #expect(opened.count == 2)
    }

    @Test func liveAgendaValidatesWritesAndRefreshesEmptyDays() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CalendarSettings(defaults: defaults)
        settings.isEnabled = true
        let source = Source()
        source.access = .fullAccess
        let center = CalendarCenter(now: { [clock] in clock.now })
        center.start(settings: settings, source: source)
        await center.loading?.value
        #expect(source.requests == 0)
        // Early tomorrow is read too, so its countdown can start before midnight.
        let today = try #require(Calendar.autoupdatingCurrent.dateInterval(of: .day, for: clock.now))
        #expect(source.dates.last?.end == today.end + CalendarCenter.leadTime)
        for (title, duration, id) in [(" ", 60.0, "work"), ("Call", 0, "work"), ("Call", 60, "other")] {
            await #expect(throws: CocoaError.self) {
                try await center.add(title: title, start: clock.now, end: clock.now + duration, link: nil, calendarID: id)
            }
        }
        #expect(source.saved.isEmpty)
        clock.advance(1440)
        center.timeMayHaveJumped()
        await center.loading?.value
        #expect(source.dates.first != source.dates.last)
        source.saved = [event("call", in: 3)]
        center.reload()
        center.stop()
        await center.loading?.value
        #expect(!center.isConnected && center.calendars.isEmpty && center.agenda.isEmpty)
    }

    @Test func practiceCannotRequestAccessOrOpenCalls() async throws {
        let source = Source()
        let center = CalendarCenter.practice()
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CalendarSettings(defaults: defaults)
        settings.isEnabled = true
        center.start(settings: settings, source: source)
        await center.connect()
        center.openMeeting = { _ in Issue.record("Practice opened a link"); return true }
        center.join(try #require(center.agenda.first))
        #expect(source.requests == 0 && source.dates.isEmpty && center.joined == ["practice.sync"])
        center.stop()
    }

    /// Hiding its calendar, or switching the module off and on, takes the event away for a moment.
    @Test func anAnswerOutlivesTheEventLeaving() {
        let call = event("call", in: -1)
        let center = CalendarCenter(events: [call], now: { [clock] in clock.now })
        center.dismiss(call)
        center.setEvents([])
        center.setEvents([call])
        #expect(center.phase == .idle)
    }

    /// The ring shows its full ten minutes across midnight, and the center wakes itself for it.
    @Test func meetingAfterMidnightCountsDownBeforeIt() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let midnight = calendar.startOfDay(for: clock.now) + 86_400
        let call = CalendarEvent(id: "call", title: "call", start: midnight + 300, end: midnight + 2100)
        let allDay = CalendarEvent(id: "day", title: "day", start: midnight, end: midnight + 86_399, isAllDay: true)
        let began = Date()
        let center = CalendarCenter(events: [call, allDay], calendar: calendar,
                                    now: { midnight - 300.2 + Date().timeIntervalSince(began) })
        #expect(center.agenda.isEmpty)
        try await Task.sleep(for: .seconds(1))
        #expect(center.phase == .soon(call))
        #expect(center.agenda == [call])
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
        "https://meet.google.com/", "https://example.com/meet.google.com/abc", "https://name@zoom.us/j/1", "Room 4", "",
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

    /// More than three events scroll sideways, so a swipe over them must not switch modules.
    @Test func swipeOverALongDayStaysOnCalendar() throws {
        let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
        let now = CalendarSnapshot.start
        let events = (1...4).map { CalendarEvent(id: "\($0)", title: "\($0)", start: now + Double($0) * 3600, end: now + Double($0) * 3600 + 60) }
        let size = layout.bodySize(for: .expanded)
        let cards = CGPoint(x: size.width / 2, y: size.height * 0.65)
        let swipe = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -60, wheel3: 0))
        swipe.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        swipe.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -60)
        swipe.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.began.rawValue))
        let event = try #require(NSEvent(cgEvent: swipe))
        for count in [3, 4] {
            let module = CalendarModule(center: CalendarCenter(events: Array(events.prefix(count)), isPractice: true, now: { now }))
            let model = NotchViewModel(layout: layout, state: .closed, isMissionControlActive: { false })
            model.modules = [module]
            model.open()
            model.select("calendar")
            #expect(module.scrollsHorizontally(at: cards) == (count == 4))
            #expect(!module.scrollsHorizontally(at: CGPoint(x: size.width / 2, y: 4)))
            #expect(model.handleScroll(event, at: cards) == (count == 3))
            #expect(model.showsModule == (count == 4))
        }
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
