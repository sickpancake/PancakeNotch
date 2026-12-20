import Foundation
import KeepAwakeCore
import Observation

/// The Mac's power state for the Power module: read once, then when IOKit or Low Power Mode says it
/// changed. No polling, and equal readings don't redraw the notch.
@MainActor
@Observable
public final class PowerCenter {
    public private(set) var state: PowerState

    @ObservationIgnored private let read: () -> PowerState
    @ObservationIgnored private let watcher = PowerSourceWatcher()
    @ObservationIgnored private var lowPowerObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var started = false

    public init(read: @escaping () -> PowerState = PowerState.current) {
        self.read = read
        state = read()
    }

    public func start() {
        guard !started else { return }
        started = true
        watcher.start { [weak self] in self?.refresh() }
        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    public func stop() {
        started = false
        watcher.stop()
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
        lowPowerObserver = nil
    }

    public func refresh() {
        let next = read()
        if next != state { state = next }
    }
}
