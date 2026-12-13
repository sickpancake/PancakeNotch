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

    /// - Parameter others: other modules to show beside it (Now Playing).
    public static func models(layout: NotchLayout, others: () -> [any NotchModule]) -> [NotchViewModel] {
        func model(_ state: NotchState, _ modules: [any NotchModule], setUp: (NotchViewModel) -> Void = { _ in }) -> NotchViewModel {
            let model = NotchViewModel(layout: layout, state: state, arrangement: ModuleArrangement())
            model.modules = modules
            setUp(model)
            return model
        }
        func join(_ center: CalendarCenter) { center.agenda.first.map(center.join) }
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
        ]
    }
}
