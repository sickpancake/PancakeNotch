import AppKit
@testable import CalendarCore
@testable import ModuleCalendar
import NotchCore
import Testing

extension CalendarLayoutTests {
    private func attach(_ module: CalendarModule) -> NotchViewModel {
        let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))
        let model = NotchViewModel(layout: layout, state: .expanded)
        model.modules = [module]
        return model
    }

    @Test(arguments: [CalendarPage.upNext, .timeline, .week])
    func escapeReturnsToTheSameLayoutAndDate(_ page: CalendarPage) throws {
        let module = CalendarSnapshot.module()
        let model = attach(module)
        let preview = CalendarModule(center: module.center, presents: false)
        var focused = false
        model.requestKeyFocus = { focused = true }
        module.show(page)
        let day = module.center.week?[1]
        module.selectedDay = day?.id
        let event = try #require(day?.events.first ?? module.center.agenda.first)
        module.openDetails(event)
        #expect(focused && module.selectedEvent == event && module.details != nil)
        #expect(preview.selectedEvent == nil)
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: 0, context: nil, characters: "\u{1b}",
                                                  charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        #expect(model.handleKey(escape))
        #expect(module.selectedEvent == nil && module.details == nil && model.state == .expanded)
        #expect(module.page == page && module.selectedDay == day?.id)
        #expect(!module.handleKey(escape))
        module.openDetails(event)
        module.notchDidClose()
        #expect(module.details == nil && module.selectedEvent == nil && module.selectedDay == nil)
    }

    @Test func allDayEndsAreExclusiveAndTimedEventsCanCrossMidnight() throws {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = try #require(calendar.date(byAdding: .day, value: 1, to: start))
        var trip = CalendarEvent(id: "trip", title: "Trip", start: start, end: end, isAllDay: true)
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        #expect(CalendarText.dateAndTime(trip).contains(start.formatted(style)))
        #expect(!CalendarText.dateAndTime(trip).contains(end.formatted(style)))
        trip.end += 86400
        #expect(CalendarText.dateAndTime(trip).contains(end.formatted(style)))
        trip.isAllDay = false
        trip.start = end - 1800
        trip.end = end + 1800
        #expect(CalendarText.dateAndTime(trip) == (trip.start..<trip.end).formatted(date: .abbreviated, time: .shortened))
    }

    @Test func webLinksAreExplicitAndCallTokensStayOutOfDetails() throws {
        var call = event("call", 9, 10)
        call.location = "📍 Room 1 • https://example.com/map"
        let meeting = try #require(URL(string: "https://zoom.us/j/123?pwd=secret"))
        let notes = "Agenda https://example.com/agenda\nCall \(meeting.absoluteString)\nfile:///tmp/private"
        let details = CalendarDetails(event: call, calendarName: "Work", notes: notes, url: meeting)
        #expect(details.url == nil && details.meeting?.url == meeting)
        #expect(!details.contains(meeting))
        #expect(!String(details.notes.characters).contains("secret"))
        #expect(details.contains(try #require(URL(string: "https://example.com/agenda"))))
        #expect(details.contains(try #require(URL(string: "https://example.com/map"))))
        #expect(!details.contains(URL(fileURLWithPath: "/tmp/private")))
        for raw in ["file:///tmp/test", "javascript:doSomething()", "mailto:someone@example.com", "myapp://edit",
                    "https:///no-host", "https://name:pass@example.com/fake"] {
            let url = try #require(URL(string: raw))
            let unsafe = CalendarDetails(event: call, calendarName: "Work", notes: raw, url: url)
            #expect(unsafe.url == nil && !unsafe.contains(url))
        }
    }

    @Test func practiceLinksAndFinishedCallsNeverOpen() throws {
        let module = CalendarSnapshot.module()
        let center = module.center
        center.openURL = { _ in Issue.record("Opened a practice link"); return true }
        module.openDetails(try #require(center.agenda.first))
        #expect(!module.openLink(try #require(module.details?.url)))
        var past = event("done", 8, 9)
        past.link = MeetingLink.find(in: ["https://zoom.us/j/1"])
        let done = CalendarCenter(events: [past], isPractice: true, now: { day + 36000 })
        let timeline = CalendarModule(center: done)
        timeline.show(.timeline)
        timeline.openDetails(past)
        #expect(timeline.selectedEvent == past)
        done.join(past)
        #expect(done.joined.isEmpty)
    }

    @Test func onlyTheSelectedOccurrenceCanOpenLinksAndOnlyWhileVisible() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CalendarSettings(defaults: defaults)
        settings.isEnabled = true
        let source = CalendarCenterTests.Source()
        source.access = .fullAccess
        let now = day + 12 * 3600
        let center = CalendarCenter(calendar: calendar, now: { now })
        let module = CalendarModule(center: center, settings: settings, presents: false)
        let model = attach(module)
        defer { model.modules = []; center.stop() }
        let first = event("sync:1", 13, 14)
        let second = CalendarEvent(id: "sync:2", title: first.title, start: day + 36 * 3600, end: day + 37 * 3600, calendarID: "work")
        source.saved = [first, second]
        let link = try #require(URL(string: "https://example.com/agenda"))
        source.url = link
        source.notes = "Join https://zoom.us/j/42"
        var opened: [URL] = []
        center.openURL = { opened.append($0); return true }
        center.notifications = NotificationCenter()
        center.start(settings: settings, source: source)
        module.show(.week)
        await center.loading?.value
        #expect(source.detailRequests.isEmpty)
        // The notch and Overview's preview can open the same event at once. The first one's call link must not fail the other.
        let preview = CalendarModule(center: center, presents: false)
        source.beforeDetails = { await Task.yield() }
        module.openDetails(second)
        preview.openDetails(second)
        await module.loadingDetails?.value
        await preview.loadingDetails?.value
        #expect(source.detailRequests == [second.id, second.id])
        #expect(module.details?.calendarName == "Work" && preview.details?.calendarName == "Work")
        #expect(await center.details(for: second) != nil)
        #expect(opened.isEmpty)
        let call = try #require(module.selectedEvent)
        #expect(call.link?.provider == .zoom && center.week?[1].events.first == call)
        #expect(center.agenda == [first])
        #expect(!module.openLink(try #require(URL(string: "https://example.com/unrelated"))))
        #expect(module.openLink(link))
        center.join(call)
        #expect(opened == [link, try #require(call.link?.url)])
        settings.hiddenIDs = ["work"]
        #expect(module.selectedEvent == nil && !module.openLink(link))
        center.reload()
        await center.loading?.value
        settings.hiddenIDs = []
        center.reload()
        await center.loading?.value
        module.openDetails(first)
        await module.loadingDetails?.value
        source.access = .denied
        #expect(!module.openLink(link))
        center.reload()
        #expect(module.selectedEvent == nil && opened.count == 2)
    }

    @Test func backDiscardsALateLookupAndNotesRefreshWithoutAnAgendaChange() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = CalendarSettings(defaults: defaults)
        settings.isEnabled = true
        let source = CalendarCenterTests.Source()
        source.access = .fullAccess
        let now = day + 12 * 3600
        let center = CalendarCenter(calendar: calendar, now: { now })
        let module = CalendarModule(center: center, settings: settings, presents: false)
        let model = attach(module)
        defer { model.modules = []; center.stop() }
        let first = event("a", 13, 14), second = event("b", 14, 15)
        source.saved = [first, second]
        center.notifications = NotificationCenter()
        center.start(settings: settings, source: source)
        await center.loading?.value
        source.notes = "Old notes"
        let link = try #require(URL(string: "https://example.com/agenda"))
        source.url = link
        center.openURL = { _ in true }
        var delayed: CheckedContinuation<Void, Never>?
        source.beforeDetails = { await withCheckedContinuation { delayed = $0 } }
        module.openDetails(first)
        let lookup = try #require(module.loadingDetails)
        for _ in 0..<500 where delayed == nil { await Task.yield() }
        let pending = try #require(delayed)
        module.back()
        source.beforeDetails = nil
        source.notes = "New notes"
        module.openDetails(second)
        await module.loadingDetails?.value
        pending.resume()
        await lookup.value
        #expect(module.selectedEvent == second && module.details?.notes == AttributedString("New notes"))
        // A sync in the background: what you're reading stays until the new notes are ready.
        delayed = nil
        source.beforeDetails = { await withCheckedContinuation { delayed = $0 } }
        source.notes = "Edited"
        center.reload()
        await center.loading?.value
        for _ in 0..<500 where delayed == nil { await Task.yield() }
        let refresh = try #require(delayed)
        #expect(module.details?.notes == AttributedString("New notes"))
        #expect(!module.openLink(link)) // The sync may have removed it.
        // Another sync lands just as the lookup finishes: the notes must not blink away.
        source.beforeDetails = nil
        source.afterDetails = {
            source.afterDetails = nil
            center.setEvents([first, second])
        }
        refresh.resume()
        var blinked = false
        for _ in 0..<500 where module.details?.notes != AttributedString("Edited") {
            blinked = blinked || module.details == nil
            await Task.yield()
        }
        #expect(!blinked)
        #expect(module.details?.notes == AttributedString("Edited") && module.openLink(link))
        source.saved = [first]
        center.reload()
        await center.loading?.value
        #expect(module.selectedEvent == nil)
        module.notchDidClose()
        #expect(module.details == nil && module.loadingDetails == nil)
    }
}
