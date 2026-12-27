import EventKit

public struct CalendarChoice: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let account: String?
    public let writable: Bool
    public var name: String { [title, account].compactMap { $0 }.joined(separator: " · ") }

    init(id: String, name: String, account: String? = nil, writable: Bool) {
        self.id = id
        self.title = name
        self.account = account
        self.writable = writable
    }
}

struct CalendarDay: Sendable {
    let calendars: [CalendarChoice]
    let events: [CalendarEvent]
}

protocol CalendarSource: Sendable {
    @MainActor var access: EKAuthorizationStatus { get }
    func requestAccess() async throws
    func day(_ interval: DateInterval, excluding hidden: Set<String>) async -> CalendarDay
    func add(title: String, start: Date, end: Date, calendarID: String) async throws
}

/// EventKit queries are synchronous. Keep the store and its objects together off the main actor.
actor AppleCalendarStore: CalendarSource {
    private lazy var store = EKEventStore()

    nonisolated var access: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    nonisolated func requestAccess() async throws {
        // Permission is app-wide. Keep the actor's store out of the async prompt.
        _ = try await EKEventStore().requestFullAccessToEvents()
    }

    func day(_ interval: DateInterval, excluding hidden: Set<String>) -> CalendarDay {
        let calendars = store.calendars(for: .event)
        let defaultID = store.defaultCalendarForNewEvents?.calendarIdentifier
        let choices = calendars.map {
            CalendarChoice(id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title,
                           writable: $0.allowsContentModifications)
        }.sorted { ($0.id != defaultID ? 1 : 0, $0.name) < ($1.id != defaultID ? 1 : 0, $1.name) }
        let visible = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else { return CalendarDay(calendars: choices, events: []) }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: visible)
        let events = store.events(matching: predicate).compactMap { event -> CalendarEvent? in
            guard event.status != .canceled, let start = event.startDate, let end = event.endDate else { return nil }
            // Recurring occurrences share the calendar item identifier.
            let id = "\(event.calendarItemIdentifier):\(start.timeIntervalSinceReferenceDate)"
            return CalendarEvent(id: id, title: event.title ?? String(localized: "Untitled event"), start: start, end: end,
                                 isAllDay: event.isAllDay, location: event.location,
                                 link: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]),
                                 isDeclined: event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true)
        }
        return CalendarDay(calendars: choices, events: events)
    }

    func add(title: String, start: Date, end: Date, calendarID: String) throws {
        guard access == .fullAccess, let calendar = store.calendar(withIdentifier: calendarID),
              calendar.allowsContentModifications else { throw CocoaError(.fileWriteNoPermission) }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.startDate = start
        event.endDate = end
        try store.save(event, span: .thisEvent)
    }
}
