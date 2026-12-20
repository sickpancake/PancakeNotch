import Foundation
import HotKey
import NotchCore
import Observation

/// What a global shortcut activates: the notch itself or one module's page.
enum ShortcutTarget: Hashable, Sendable {
    case toggleNotch
    case module(String)

    var defaultsKey: String {
        switch self {
        case .toggleNotch: "toggleNotchShortcut"
        case .module(let id): "moduleShortcut.\(id)"
        }
    }
}

/// Abstracts `GlobalHotKey` so `ShortcutController` can be unit-tested without Carbon registrations.
@MainActor
protocol HotKeyRegistration: AnyObject {
    func register(_ hotKey: HotKey) throws(GlobalHotKey.RegistrationError)
    func unregister()
}

extension GlobalHotKey: HotKeyRegistration {}

/// The user's system-wide shortcuts (open/close the notch, plus optional per-module jumps),
/// saved in preferences and registered with Carbon. Unassigned by default (ADR-0028).
@MainActor
@Observable
final class ShortcutController {
    private(set) var shortcuts: [ShortcutTarget: HotKey] = [:]
    private(set) var errorMessages: [ShortcutTarget: String] = [:]

    /// The main open/close-notch shortcut.
    var shortcut: HotKey? { shortcuts[.toggleNotch] }
    /// Any registration or conflict error on the main notch shortcut.
    var errorMessage: String? { errorMessages[.toggleNotch] }

    /// Which target is currently recording a new shortcut. While non-nil, all shortcuts are paused
    /// so pressing an existing binding doesn't fire it.
    var recordingTarget: ShortcutTarget? {
        didSet {
            guard recordingTarget != oldValue else { return }
            if recordingTarget != nil {
                unregisterAll()
            } else {
                reregisterAll()
            }
        }
    }

    /// True while any recorder is listening for keys.
    var isRecording: Bool {
        get { recordingTarget != nil }
        set { recordingTarget = newValue ? .toggleNotch : nil }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let knownModules: [String]
    @ObservationIgnored private var activeModules: Set<String>
    @ObservationIgnored private var registrations: [ShortcutTarget: any HotKeyRegistration] = [:]
    @ObservationIgnored private let makeRegistration: @MainActor (@escaping @MainActor () -> Void) -> any HotKeyRegistration
    @ObservationIgnored private let toggleAction: @MainActor () -> Void
    @ObservationIgnored private let moduleAction: @MainActor (String) -> Void

    init(
        defaults: UserDefaults = .standard,
        knownModules: [String] = ModuleArrangement.knownModules,
        activeModules: Set<String>? = nil,
        makeRegistration: (@MainActor (@escaping @MainActor () -> Void) -> any HotKeyRegistration)? = nil,
        action: @escaping @MainActor () -> Void,
        moduleAction: (@MainActor (String) -> Void)? = nil
    ) {
        self.defaults = defaults
        self.knownModules = knownModules
        self.activeModules = activeModules ?? Set(knownModules)
        self.makeRegistration = makeRegistration ?? { GlobalHotKey(action: $0) }
        self.toggleAction = action
        self.moduleAction = moduleAction ?? { _ in }

        loadSavedShortcuts()
        reregisterAll()
    }

    func shortcut(for target: ShortcutTarget) -> HotKey? {
        shortcuts[target]
    }

    func errorMessage(for target: ShortcutTarget) -> String? {
        errorMessages[target]
    }

    func isRecording(_ target: ShortcutTarget) -> Bool {
        recordingTarget == target
    }

    /// True if any active global shortcut is ⌘K (which macOS intercepts before the window's search).
    var usesCommandK: Bool {
        for (target, hotKey) in shortcuts where isTargetActive(target) {
            if hotKey.keyLabel.uppercased() == "K", hotKey.modifierFlags == .command {
                return true
            }
        }
        return false
    }

    /// Updates which modules are currently switched on. Disabled modules keep their saved shortcuts
    /// in preferences, but their system hot keys are unregistered until turned back on.
    func setActiveModules(_ moduleIDs: Set<String>) {
        guard moduleIDs != activeModules else { return }
        let removed = activeModules.subtracting(moduleIDs)
        let added = moduleIDs.subtracting(activeModules)
        let retainedModuleIDs = activeModules.intersection(moduleIDs)
        var acceptedAdded: Set<String> = []
        activeModules = moduleIDs

        for id in removed {
            let target = ShortcutTarget.module(id)
            registrations[target]?.unregister()
            errorMessages[target] = nil
        }
        guard !isRecording else { return }
        for id in knownModules where added.contains(id) {
            let target = ShortcutTarget.module(id)
            guard let candidate = shortcuts[target] else { continue }
            let activeConflictModuleIDs = retainedModuleIDs.union(acceptedAdded)
            if let conflict = internalConflictMessage(
                for: candidate,
                assigningTo: target,
                activeModuleIDs: activeConflictModuleIDs
            ) {
                registrations[target]?.unregister()
                errorMessages[target] = conflict
                continue
            }
            acceptedAdded.insert(id)
            errorMessages[target] = register(candidate, for: target)
        }
    }

    /// Uses `newShortcut` for `target` if it's free; otherwise keeps the old one and explains why.
    func set(_ newShortcut: HotKey?, for target: ShortcutTarget = .toggleNotch) {
        guard let newShortcut else {
            registrations[target]?.unregister()
            errorMessages[target] = nil
            shortcuts[target] = nil
            defaults.removeObject(forKey: target.defaultsKey)
            return
        }

        if let conflict = internalConflictMessage(for: newShortcut, assigningTo: target) {
            errorMessages[target] = conflict
            if isTargetActive(target), !isRecording {
                _ = register(shortcuts[target], for: target)
            }
            return
        }

        if isTargetActive(target), !isRecording {
            if let problem = register(newShortcut, for: target) {
                _ = register(shortcuts[target], for: target)
                errorMessages[target] = problem
                return
            }
        }

        errorMessages[target] = nil
        shortcuts[target] = newShortcut
        if let data = try? JSONEncoder().encode(newShortcut) {
            defaults.set(data, forKey: target.defaultsKey)
        }
    }

    /// Releases every Carbon registration without touching saved preferences (used by snapshots).
    func unregisterAll() {
        for registration in registrations.values {
            registration.unregister()
        }
    }

    private func loadSavedShortcuts() {
        if let data = defaults.data(forKey: ShortcutTarget.toggleNotch.defaultsKey),
           let hotKey = try? JSONDecoder().decode(HotKey.self, from: data) {
            shortcuts[.toggleNotch] = hotKey
        }
        for id in knownModules {
            let target = ShortcutTarget.module(id)
            if let data = defaults.data(forKey: target.defaultsKey),
               let hotKey = try? JSONDecoder().decode(HotKey.self, from: data) {
                shortcuts[target] = hotKey
            }
        }
    }

    private func reregisterAll() {
        guard !isRecording else {
            unregisterAll()
            return
        }
        var seen: [(hotKey: HotKey, target: ShortcutTarget)] = []
        let orderedTargets: [ShortcutTarget] = [.toggleNotch] + knownModules.map { .module($0) }
        for target in orderedTargets {
            guard isTargetActive(target), let candidate = shortcuts[target] else {
                registrations[target]?.unregister()
                errorMessages[target] = nil
                continue
            }
            if let owner = seen.first(where: { $0.hotKey == candidate })?.target {
                registrations[target]?.unregister()
                errorMessages[target] = conflictMessage(for: candidate, ownedBy: owner)
                continue
            }
            seen.append((candidate, target))
            errorMessages[target] = register(candidate, for: target)
        }
    }

    private func isTargetActive(_ target: ShortcutTarget) -> Bool {
        switch target {
        case .toggleNotch: true
        case .module(let id): activeModules.contains(id)
        }
    }

    private func internalConflictMessage(
        for candidate: HotKey,
        assigningTo target: ShortcutTarget,
        activeModuleIDs: Set<String>? = nil
    ) -> String? {
        let activeModuleIDs = activeModuleIDs ?? activeModules
        if target != .toggleNotch, shortcuts[.toggleNotch] == candidate {
            return conflictMessage(for: candidate, ownedBy: .toggleNotch)
        }
        for id in knownModules where activeModuleIDs.contains(id) {
            let otherTarget = ShortcutTarget.module(id)
            guard otherTarget != target, shortcuts[otherTarget] == candidate else { continue }
            return conflictMessage(for: candidate, ownedBy: otherTarget)
        }
        return nil
    }

    private func conflictMessage(for candidate: HotKey, ownedBy owner: ShortcutTarget) -> String {
        switch owner {
        case .toggleNotch:
            return String(localized: "\(candidate.displayString) is already used for opening the notch. Try a different one.")
        case .module(let id):
            let name = ModuleCatalog.info(id).title
            return String(localized: "\(candidate.displayString) is already used for \(name). Try a different one.")
        }
    }

    private func registration(for target: ShortcutTarget) -> any HotKeyRegistration {
        if let existing = registrations[target] { return existing }
        let created: any HotKeyRegistration
        switch target {
        case .toggleNotch:
            created = makeRegistration(toggleAction)
        case .module(let id):
            created = makeRegistration { [moduleAction] in moduleAction(id) }
        }
        registrations[target] = created
        return created
    }

    /// Registers `candidate` system-wide (or nothing while recording). Returns a message for the
    /// user if it couldn't be registered.
    private func register(_ candidate: HotKey?, for target: ShortcutTarget) -> String? {
        guard let candidate, !isRecording, isTargetActive(target) else {
            registrations[target]?.unregister()
            return nil
        }
        do {
            try registration(for: target).register(candidate)
            return nil
        } catch .alreadyTaken {
            return String(localized: "\(candidate.displayString) is already used by another app. Try a different one.")
        } catch {
            return String(localized: "Couldn't set that shortcut. Try a different one.")
        }
    }
}
