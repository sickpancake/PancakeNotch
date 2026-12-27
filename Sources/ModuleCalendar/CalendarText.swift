import CalendarCore
import Foundation

/// Calendar's words, shared by the page, the ear, the strip and the widgets.
@MainActor
enum CalendarText {
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// "10:00 – 10:30 AM", or "All day".
    static func range(_ event: CalendarEvent) -> String {
        event.isAllDay ? String(localized: "All day", comment: "Calendar: an all-day event")
            : (event.start..<event.end).formatted(date: .omitted, time: .shortened)
    }

    static func dateAndTime(_ event: CalendarEvent) -> String {
        // EventKit's all-day end is the first midnight after the event.
        let last = event.isAllDay ? max(event.start, event.end - 1) : event.end
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        let firstDay = event.start.formatted(style)
        if Calendar.current.isDate(event.start, inSameDayAs: last) {
            return firstDay + " · " + range(event)
        }
        if event.isAllDay { return firstDay + " – " + last.formatted(style) + " · " + range(event) }
        return (event.start..<event.end).formatted(date: .abbreviated, time: .shortened)
    }

    /// An event's tooltip: a narrow Timeline block has no room for its name.
    static func tip(_ event: CalendarEvent) -> String { event.title + "\n" + range(event) }

    /// "9m" beside the notch.
    static func ear(minutes: Int) -> String {
        String(localized: "\(minutes)m", comment: "Calendar ear: minutes until the next event, as short as possible")
    }

    /// "in 9 min", "now", or the start time when it's further off.
    static func when(_ event: CalendarEvent, _ center: CalendarCenter) -> String {
        if event.isAllDay { return range(event) }
        if center.isNow(event) { return String(localized: "now", comment: "Calendar: the event is on now") }
        if center.phase.event?.id == event.id, let minutes = center.minutesLeft {
            return String(localized: "in \(minutes) min", comment: "Calendar: minutes until the event starts")
        }
        return time(event.start)
    }

    /// The next event's top line: "10:00 – 10:30 AM", and once it's due "in 2 min · 10:00 AM" or
    /// "now · until 10:30 AM".
    static func line(_ event: CalendarEvent, _ center: CalendarCenter) -> String {
        if event.isAllDay { return range(event) }
        if center.isNow(event) {
            return when(event, center) + " · " + String(localized: "until \(time(event.end))", comment: "Calendar: when the event that's on now ends")
        }
        if center.phase.event?.id == event.id { return when(event, center) + " · " + time(event.start) }
        return range(event)
    }

    static func join(_ link: MeetingLink) -> String {
        String(localized: "Join \(link.provider.name)", comment: "Calendar: join the video call, e.g. Join Zoom")
    }

    static func joined(isPractice: Bool) -> String {
        isPractice ? String(localized: "Joined", comment: "Calendar practice meeting status")
            : String(localized: "Link opened", comment: "Calendar: the meeting link opened but attendance is unknown")
    }

    /// The strip's words and what VoiceOver says, for an event about to start or one that waits.
    static func strip(_ phase: CalendarPhase) -> (title: String, detail: String, spoken: String)? {
        switch phase {
        case .imminent(let event):
            let detail = String(localized: "starts in 1 min", comment: "Calendar strip")
            return (event.title, detail, event.title + ", " + detail)
        case .waiting(let event):
            let detail = String(localized: "started", comment: "Calendar strip: the meeting began")
            return (event.title, detail, event.title + ", " + detail)
        default:
            return nil
        }
    }

    /// The menu's and VoiceOver's status: "Design sync in 9 min".
    static func status(_ center: CalendarCenter) -> String? {
        guard let event = center.phase.event else { return nil }
        if case .waiting = center.phase {
            return String(localized: "\(event.title) started", comment: "Calendar status: the meeting began and waits for you")
        }
        return event.title + " " + when(event, center)
    }

    static func spoken(_ event: CalendarEvent, _ center: CalendarCenter) -> String {
        var parts = [event.title, center.isNow(event) ? String(localized: "now", comment: "Calendar: the event is on now") + ", " + range(event) : range(event)]
        if let location = event.location, !location.isEmpty { parts.append(location) }
        if center.joined.contains(event.id) { parts.append(joined(isPractice: center.isPractice)) }
        return parts.joined(separator: ", ")
    }
}
