import CalendarCore
import Foundation
import NotchCore

/// Notch states for the off-screen snapshot (`PANCAKENOTCH_SNAPSHOT`): Calendar's ear in each phase, its
/// strips, and its page with events, with a call that waits, joined, empty and not connected.
@MainActor
public enum CalendarSnapshot {
    /// A fixed moment, so the pictures don't change between runs.
    public nonisolated static let start = Date(timeIntervalSinceReferenceDate: 800_000_000 + 10 * 3600)

    /// - Parameter minutes: how long after the practice day begins (its first call starts at 2).
    public static func module(after minutes: Double = 0, events: Bool = true, isConnected: Bool = true,
                              setUp: (CalendarCenter) -> Void = { _ in }) -> CalendarModule {
        let now = start.addingTimeInterval(minutes * 60)
        let center = CalendarCenter(events: events ? CalendarCenter.practiceEvents(from: start) : [], isPractice: true, now: { now })
        center.isConnected = isConnected
        setUp(center)
        let module = CalendarModule(center: center, presents: false)
        module.isSnapshot = true
        return module
    }

    private static func timeline(busy: Bool = false, at minute: Double, others: Int = 0) -> CalendarModule {
        let day = Calendar.current.startOfDay(for: start)
        let now = day + minute * 60
        func event(_ title: String, _ hour: Double, _ length: Double, allDay: Bool = false, link: MeetingLink? = nil) -> CalendarEvent {
            CalendarEvent(id: title, title: title, start: day + hour * 3600, end: day + (hour + length) * 3600,
                          isAllDay: allDay, link: link)
        }
        let events = busy ? [
            event("Spirit Week", 0, 24, allDay: true), event("Standup", 9, 0.5),
            event("Design review", 10, 1.5, link: MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])),
            event("Lunch", 12.5, 1), event("Lecture", 14, 1.5), event("Team call", 15, 1.5),
            event("Train", 17, 0.5), event("Dinner", 19, 1.5),
        ] : [
            event("Holiday", 0, 24, allDay: true), event("Winter break", 0, 24, allDay: true),
            event("Language practice", 19, 0.25),
        ] + ["Presentation rehearsal with everyone", "Call"].prefix(others).map { event($0, 19, 0.25) }
        let module = CalendarModule(center: CalendarCenter(events: events, now: { now }), presents: false)
        module.isSnapshot = true
        module.show(.timeline)
        return module
    }

    /// - Parameter others: other modules to show beside it (Now Playing).
    public static func models(layout: NotchLayout, others: () -> [any NotchModule]) -> [NotchViewModel] {
        func model(_ state: NotchState, _ modules: [any NotchModule], setUp: (NotchViewModel) -> Void = { _ in }) -> NotchViewModel {
            let model = NotchViewModel(layout: layout, state: state, arrangement: ModuleArrangement())
            model.modules = modules
            setUp(model)
            return model
        }
        func join(_ center: CalendarCenter) { center.agenda.first.map(center.join) }
        func week(_ offset: Int) -> NotchViewModel {
            let calendar = module()
            calendar.show(.week)
            let result = model(.expanded, [calendar])
            calendar.selectedDay = calendar.center.week?[offset].id
            return result
        }
        func details(_ index: Int) -> NotchViewModel {
            let calendar = module()
            let result = model(.expanded, [calendar])
            calendar.openDetails(calendar.center.agenda[index])
            return result
        }
        return [
            model(.compact, [module()]),
            model(.compact, others() + [module()]),
            model(.compact, [module(after: 1.5)]) { $0.peekForSnapshot($0.modules[0]) },
            model(.compact, [module(after: 3)]) { $0.peekForSnapshot($0.modules[0]) },
            model(.expanded, [module()]),
            model(.expanded, [module(after: 3)]),
            model(.expanded, [module(after: 3, setUp: join)]),
            model(.expanded, [module(after: 45)]),
            model(.expanded, [module(events: false)]),
            model(.expanded, [module(events: false, isConnected: false)]),
            model(.expanded, [timeline(at: 1150)]) { $0.openAppPage = { _ in } },
            model(.expanded, [timeline(at: 1130, others: 2)]) { $0.openAppPage = { _ in } },
            model(.expanded, [timeline(busy: true, at: 620)]) { $0.openAppPage = { _ in } },
            week(0),
            week(1),
            week(2),
            details(0),
            details(2),
        ]
    }
}
