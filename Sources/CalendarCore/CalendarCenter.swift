import AppKit
import EventKit
import Observation

public struct CalendarWeekDay: Identifiable, Sendable {
    public let id: Date
    public let events: [CalendarEvent]
}

/// Where the next event stands, which decides what the notch shows beside itself.
public enum CalendarPhase: Equatable, Sendable {
    /// Nothing within ten minutes: no ear.
    case idle
    /// Starts within ten minutes: the countdown ring.
    case soon(CalendarEvent)
    /// Starts within a minute: the ring, and a strip under the notch.
    case imminent(CalendarEvent)
    /// It started, it has a call to join, and you haven't joined or dismissed it yet.
    case waiting(CalendarEvent)

    public var event: CalendarEvent? {
        switch self {
        case .idle: nil
        case .soon(let event), .imminent(let event), .waiting(let event): event
        }
    }
}

/// The day's events and where the next one stands. It sleeps until the next moment something changes
/// (ten minutes before, each minute after that, the start, the end), so nothing polls.
@MainActor
@Observable
public final class CalendarCenter {
    /// The countdown starts this long before an event.
    public static let leadTime: TimeInterval = 600
    /// The strip shows this long before an event.
    public static let stripTime: TimeInterval = 60
    /// How long a started meeting waits for you before it gives up asking.
    public static let waitTime: TimeInterval = 300

    /// Today's events that haven't ended, declined ones left out, in the order they start.
    public private(set) var agenda: [CalendarEvent] = []
    /// A store change can edit only the notes, leaving the agenda unchanged.
    public private(set) var eventsRevision = 0
    public private(set) var phase = CalendarPhase.idle
    /// Whole minutes until the event that counts down starts, rounded up ("9m"); `nil` when none does.
    public private(set) var minutesLeft: Int?
    /// Events you joined from the notch.
    public private(set) var joined: Set<String> = []
    @ObservationIgnored private var openedLinks: [String: MeetingLink] = [:]
    /// Goes up each time the Mac woke or the clock changed: the ring starts again from the new time.
    public private(set) var clockEpoch = 0
    /// Something fills it with events. Off, the page says no calendar is connected instead of "nothing today".
    public var isConnected: Bool
    /// A practice copy: every upcoming event shows, also past midnight, and Join opens nothing.
    public let isPractice: Bool
    public private(set) var calendars: [CalendarChoice] = []
    public private(set) var needsSettings = false
    public private(set) var requesting = false
    public private(set) var accessError: String?
    @ObservationIgnored private var source: (any CalendarSource)?
    @ObservationIgnored private var settings: CalendarSettings?
    @ObservationIgnored private(set) var loading: Task<Void, Never>?
    @ObservationIgnored var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    /// Tests set their own, so one test's notification can't reload another's calendar.
    @ObservationIgnored var notifications: NotificationCenter?

    /// A joined event changes from upcoming to current without changing the countdown phase.
    private var lastRefresh: Date = .distantPast

    private var events: [CalendarEvent] = []
    // The real notch and the live preview on Overview can both be open.
    @ObservationIgnored private var weekViewers: Set<ObjectIdentifier> = []
    private var weekEvents: [CalendarEvent]?
    @ObservationIgnored private var dismissed: Set<String> = []
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    public init(events: [CalendarEvent] = [], isPractice: Bool = false, calendar: Calendar = .autoupdatingCurrent,
                now: @escaping () -> Date = Date.init) {
        self.isPractice = isPractice
        isConnected = isPractice || !events.isEmpty
        self.calendar = calendar
        clock = now
        setEvents(events)
    }

    public var now: Date { clock() }

    /// The countdown can include early tomorrow. The timeline stays on today's calendar day.
    public var todayEvents: [CalendarEvent] {
        guard let day = calendar.dateInterval(of: .day, for: lastRefresh) else { return [] }
        return events.filter { $0.start < day.end && $0.end > day.start }
    }

    public var week: [CalendarWeekDay]? {
        guard let weekEvents else { return nil }
        let today = calendar.startOfDay(for: lastRefresh)
        return (0..<7).compactMap { offset in
            guard let start = calendar.date(byAdding: .day, value: offset, to: today),
                  let day = calendar.dateInterval(of: .day, for: start) else { return nil }
            let entries = weekEvents.filter { $0.start < day.end && $0.end > max(lastRefresh, day.start) }
            return CalendarWeekDay(id: day.start, events: entries.filter { !$0.isAllDay } + entries.filter(\.isAllDay))
        }
    }

    public func showWeek(for viewer: AnyObject) {
        weekViewers.insert(ObjectIdentifier(viewer))
        if source == nil {
            weekEvents = events + (isPractice ? sampleWeek() : [])
        } else {
            reload()
        }
    }

    public func hideWeek(for viewer: AnyObject) {
        guard weekViewers.remove(ObjectIdentifier(viewer)) != nil, weekViewers.isEmpty else { return }
        weekEvents = nil
        // A pending store change still needs to refresh today's reminders.
        if loading != nil { reload() }
    }

    /// Only the real notch starts a source. Restoring the module never requests permission.
    public func start(settings: CalendarSettings) {
        start(settings: settings, source: AppleCalendarStore())
    }

    func start(settings: CalendarSettings, source: any CalendarSource) {
        guard !isPractice, settings.isEnabled, self.source == nil else { return }
        self.settings = settings
        self.source = source
        start()
        reload()
        for name in [Notification.Name.EKEventStoreChanged, NSApplication.didBecomeActiveNotification] {
            observe(name) { $0.reload() }
        }
    }

    public func connect() async {
        guard let source, settings?.isEnabled == true, !requesting else { return }
        if needsSettings {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            return
        }
        requesting = true
        defer { requesting = false }
        accessError = nil
        do {
            try await source.requestAccess()
        } catch {
            accessError = String(localized: "Couldn't connect to Calendar. Try again.")
        }
        reload()
    }

    public func reload() {
        guard let source, let settings, settings.isEnabled else { return }
        loading?.cancel()
        loading = nil
        let status = source.access
        needsSettings = status == .denied || status == .restricted || status == .writeOnly
        guard status == .fullAccess, let today = calendar.dateInterval(of: .day, for: now) else {
            isConnected = false
            calendars = []
            weekEvents = nil
            setEvents([])
            return
        }
        accessError = nil
        let hidden = settings.hiddenIDs
        // Early tomorrow too, so a meeting just after midnight gets its whole countdown.
        let dayLimit = today.end + Self.leadTime
        let weekEnd = weekViewers.isEmpty ? nil : calendar.date(byAdding: .day, value: 7, to: today.start)
        let span = DateInterval(start: today.start, end: weekEnd ?? dayLimit)
        loading = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let day = await source.day(span, excluding: hidden, reminderLimit: dayLimit)
            guard let self, !Task.isCancelled, settings.isEnabled else { return }
            loading = nil
            guard source.access == .fullAccess else { reload(); return }
            isConnected = true
            calendars = day.calendars
            setEvents(day.events, dayLimit: dayLimit)
        }
    }

    public func add(title: String, start: Date, end: Date, calendarID: String) async throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let source, settings?.isEnabled == true, source.access == .fullAccess, !title.isEmpty, end > start,
              calendars.contains(where: { $0.id == calendarID && $0.writable }) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        try await source.add(title: title, start: start, end: end, calendarID: calendarID)
        reload()
    }

    /// Follows wakes and clock changes, which move every "in 9 min".
    public func start() {
        guard observers.isEmpty, isConnected || source != nil else { return }
        refresh()
        observe(NSWorkspace.didWakeNotification, in: NSWorkspace.shared.notificationCenter) { $0.timeMayHaveJumped() }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged] {
            observe(name) { $0.timeMayHaveJumped() }
        }
    }

    private func observe(_ name: Notification.Name, in center: NotificationCenter = .default,
                         action: @escaping @MainActor (CalendarCenter) -> Void) {
        let center = notifications ?? center
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }))
    }

    public func stop() {
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        task?.cancel()
        loading?.cancel()
        loading = nil
        weekViewers.removeAll()
        weekEvents = nil
        if source != nil {
            source = nil
            settings = nil
            isConnected = false
            calendars = []
            accessError = nil
            setEvents([])
        }
    }

    public func timeMayHaveJumped() {
        clockEpoch += 1
        refresh()
        reload()
    }

    /// Replaces the events (a new day's, or the calendar changed).
    public func setEvents(_ events: [CalendarEvent], dayLimit: Date = .distantFuture) {
        eventsRevision += 1
        let sorted = events.filter { !$0.isDeclined && $0.end > $0.start }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        // The week must never extend the countdown, Up Next or Home's agenda.
        self.events = Array(sorted.prefix { $0.start < dayLimit })
        if !weekViewers.isEmpty, isConnected { weekEvents = sorted + (isPractice ? sampleWeek() : []) }
        // Join and Not Now are kept: an event can leave for a while (calendar hidden, module off).
        // A new link hasn't been opened, so its Join comes back.
        for event in self.events {
            if let link = event.link, let opened = openedLinks[event.id], link != opened { joined.remove(event.id) }
        }
        refresh()
    }

    public func event(id: String) -> CalendarEvent? {
        guard isConnected, let event = (weekEvents ?? events).first(where: { $0.id == id }) else { return nil }
        if let calendarID = event.calendarID, settings?.hiddenIDs.contains(calendarID) == true { return nil }
        return event
    }

    private var hasAccess: Bool {
        settings?.isEnabled == true && source?.access == .fullAccess
    }

    public func details(for event: CalendarEvent) async -> CalendarDetails? {
        // Another view's lookup can add the link below meanwhile. A real change moves the revision.
        guard !Task.isCancelled, let source, hasAccess, self.event(id: event.id) != nil else { return nil }
        let revision = eventsRevision
        guard let details = await source.details(for: event), !Task.isCancelled, hasAccess,
              revision == eventsRevision, self.event(id: event.id) != nil else { return nil }
        // A future call may have its only link in the notes. Keep just the link for its Week row.
        if event.link == nil, let meeting = details.meeting, let index = weekEvents?.firstIndex(of: event) {
            weekEvents?[index].link = meeting
        }
        return details
    }

    public func open(_ url: URL, in details: CalendarDetails, for event: CalendarEvent) -> Bool {
        guard !isPractice, hasAccess, self.event(id: event.id) == event, details.contains(url) else { return false }
        return openURL(url)
    }

    /// A future meeting can be joined only while its week is loaded. Practice never leaves the app.
    public func join(_ event: CalendarEvent) {
        guard let link = event.link, event.end > now, !joined.contains(event.id),
              agenda.contains(event) || weekEvents?.contains(event) == true else { return }
        guard isPractice || (hasAccess && self.event(id: event.id) == event && openURL(link.url)) else { return }
        // Opening a later day's link ahead of time mustn't silence its reminder on the day.
        guard agenda.contains(event) else { return }
        joined.insert(event.id)
        openedLinks[event.id] = link
        refresh()
    }

    /// "Not now" on a meeting that waits: it stops asking, and stays on the agenda with its Join.
    public func dismiss(_ event: CalendarEvent) {
        dismissed.insert(event.id)
        refresh()
    }

    public func isNow(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && event.start <= lastRefresh && lastRefresh < event.end
    }

    /// On now or starting within ten minutes: its Join is the main thing to click.
    public func isDue(_ event: CalendarEvent) -> Bool {
        !event.isAllDay && event.start.timeIntervalSince(lastRefresh) <= Self.leadTime && lastRefresh < event.end
    }

    /// The event the widgets show: the one that counts down or waits, else the one on now, else the next.
    public var nextEvent: CalendarEvent? {
        phase.event ?? agenda.first { !$0.isAllDay && isNow($0) } ?? agenda.first { !$0.isAllDay }
    }

    /// Works out the agenda and the phase for this moment, then sleeps until the next one that changes them.
    public func refresh() {
        let moment = now
        lastRefresh = moment
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: moment)) ?? .distantFuture
        // Tomorrow's timed events join once their countdown begins.
        let agenda = events.filter {
            $0.end > moment && (isPractice || $0.start < dayEnd || !$0.isAllDay && $0.start <= moment + Self.leadTime)
        }
        let phase = Self.phase(agenda, handled: joined.union(dismissed), at: moment)
        var minutes: Int?
        if case .soon(let event) = phase { minutes = Self.minutes(until: event.start, at: moment) }
        if case .imminent(let event) = phase { minutes = Self.minutes(until: event.start, at: moment) }
        if agenda != self.agenda { self.agenda = agenda }
        if phase != self.phase { self.phase = phase }
        if minutes != minutesLeft { minutesLeft = minutes }
        schedule(Self.nextChange(events.filter { $0.end > moment }, dayEnd: isPractice || events.isEmpty ? nil : dayEnd,
                                 after: moment))
    }

    static func minutes(until start: Date, at now: Date) -> Int {
        max(1, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// A started meeting that still waits comes before the next one's countdown.
    static func phase(_ agenda: [CalendarEvent], handled: Set<String>, at now: Date) -> CalendarPhase {
        let open = agenda.filter { !$0.isAllDay && !handled.contains($0.id) }
        if let late = open.last(where: { $0.link != nil && $0.start <= now && now < min($0.end, $0.start + waitTime) }) {
            return .waiting(late)
        }
        guard let next = open.first(where: { $0.start > now }) else { return .idle }
        let left = next.start.timeIntervalSince(now)
        if left <= stripTime { return .imminent(next) }
        return left <= leadTime ? .soon(next) : .idle
    }

    /// The next moment the agenda, the phase or the minutes change.
    static func nextChange(_ agenda: [CalendarEvent], dayEnd: Date?, after now: Date) -> Date? {
        var moments = [dayEnd].compactMap(\.self)
        for event in agenda where !event.isAllDay {
            // Ten minutes before, then each minute down to the start ("9m", "8m", …).
            moments += (0...Int(leadTime / 60)).map { event.start.addingTimeInterval(-Double($0) * 60) }
            moments += [event.start + waitTime, event.end]
        }
        moments += agenda.filter(\.isAllDay).map(\.end)
        return moments.filter { $0 > now }.min()
    }

    private func schedule(_ date: Date?) {
        task?.cancel()
        guard let date else { return }
        // Holds the center only between sleeps, so a practice copy that's gone isn't kept alive.
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self.map({ date.timeIntervalSince($0.now) }) else { return }
                if wait <= 0 {
                    self?.refresh()
                    return
                }
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }
}

public extension CalendarCenter {
    private func sampleWeek() -> [CalendarEvent] {
        [(1, String(localized: "Lunch with friends")), (3, String(localized: "Project review")),
         (5, String(localized: "Piano lesson"))].compactMap { offset, title in
            guard let date = calendar.date(byAdding: .day, value: offset, to: now),
                  let start = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return nil }
            return CalendarEvent(id: "practice.week.\(offset)", title: title, start: start, end: start + 3600)
        }
    }

    /// Made-up events for the app window (Modules, Learn) and the pictures: a call in two minutes, so the
    /// ring, the strip and the waiting ear all show within a short try, then two more later on.
    static func practiceEvents(from now: Date) -> [CalendarEvent] {
        func event(_ id: String, _ title: String, in minutes: Double, for length: Double, location: String? = nil,
                   link: String? = nil) -> CalendarEvent {
            CalendarEvent(id: id, title: title, start: now.addingTimeInterval(minutes * 60),
                          end: now.addingTimeInterval((minutes + length) * 60), location: location,
                          link: MeetingLink.find(in: [link]))
        }
        return [
            event("practice.sync", String(localized: "Design sync", comment: "Practice calendar event"), in: 2, for: 30,
                  link: "https://meet.google.com/abc-defg-hij"),
            event("practice.one", String(localized: "1:1 with Alex", comment: "Practice calendar event"), in: 90, for: 30,
                  link: "https://zoom.us/j/1234567890"),
            event("practice.dentist", String(localized: "Dentist", comment: "Practice calendar event"), in: 240, for: 60,
                  location: String(localized: "123 Main St", comment: "Practice calendar event's place")),
        ]
    }

    static func practice(now: @escaping () -> Date = Date.init) -> CalendarCenter {
        CalendarCenter(events: practiceEvents(from: now()), isPractice: true, now: now)
    }
}
