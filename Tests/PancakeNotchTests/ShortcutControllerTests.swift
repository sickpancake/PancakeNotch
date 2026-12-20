import AppKit
import Carbon.HIToolbox
import Foundation
import HotKey
import Testing
@testable import PancakeNotch

@MainActor
private final class FakeHotKeyRegistration: HotKeyRegistration {
    let action: @MainActor () -> Void
    private(set) var registered: HotKey?
    var shouldFail: ((HotKey) -> GlobalHotKey.RegistrationError?)?

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    func register(_ hotKey: HotKey) throws(GlobalHotKey.RegistrationError) {
        if let error = shouldFail?(hotKey) {
            throw error
        }
        registered = hotKey
    }

    func unregister() {
        registered = nil
    }

    func fire() {
        guard registered != nil else { return }
        action()
    }
}

@MainActor
struct ShortcutControllerTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "PancakeNotch.ShortcutControllerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    private func key(_ code: Int, modifiers: NSEvent.ModifierFlags, label: String) throws -> HotKey {
        try #require(HotKey(keyCode: UInt32(code), modifiers: modifiers, keyLabel: label))
    }

    @Test func moduleShortcutRegistersFiresAndClears() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var registrations: [FakeHotKeyRegistration] = []
        var openedModules: [String] = []
        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf", "notes"],
            makeRegistration: { action in
                let reg = FakeHotKeyRegistration(action: action)
                registrations.append(reg)
                return reg
            },
            action: {},
            moduleAction: { openedModules.append($0) }
        )

        let shelfKey = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        controller.set(shelfKey, for: .module("shelf"))

        #expect(controller.shortcut(for: .module("shelf")) == shelfKey)
        #expect(controller.errorMessage(for: .module("shelf")) == nil)
        #expect(defaults.data(forKey: "moduleShortcut.shelf") != nil)

        registrations.last?.fire()
        #expect(openedModules == ["shelf"])

        controller.set(nil, for: .module("shelf"))
        #expect(controller.shortcut(for: .module("shelf")) == nil)
        #expect(defaults.data(forKey: "moduleShortcut.shelf") == nil)
        #expect(registrations.last?.registered == nil)

        registrations.last?.fire()
        #expect(openedModules == ["shelf"])
    }

    @Test func conflictsWithToggleAndOtherModulesKeepOldBinding() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf", "notes"],
            makeRegistration: { FakeHotKeyRegistration(action: $0) },
            action: {}
        )

        let toggleKey = try key(kVK_ANSI_N, modifiers: [.option, .command], label: "N")
        let shelfKey = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        let notesKey = try key(kVK_ANSI_2, modifiers: [.control, .command], label: "2")

        controller.set(toggleKey, for: .toggleNotch)
        controller.set(shelfKey, for: .module("shelf"))
        controller.set(notesKey, for: .module("notes"))

        // Same as toggle -> error, old Shelf binding kept.
        controller.set(toggleKey, for: .module("shelf"))
        #expect(controller.shortcut(for: .module("shelf")) == shelfKey)
        #expect(controller.errorMessage(for: .module("shelf")) != nil)

        // Same as another module -> error, old Notes binding kept.
        controller.set(shelfKey, for: .module("notes"))
        #expect(controller.shortcut(for: .module("notes")) == notesKey)
        #expect(controller.errorMessage(for: .module("notes")) != nil)
    }

    @Test func externalAlreadyTakenKeepsOldBinding() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let takenKey = try key(kVK_ANSI_9, modifiers: [.control, .command], label: "9")
        let shelfKey = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        var regs: [FakeHotKeyRegistration] = []

        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf"],
            makeRegistration: { action in
                let reg = FakeHotKeyRegistration(action: action)
                reg.shouldFail = { $0 == takenKey ? .alreadyTaken : nil }
                regs.append(reg)
                return reg
            },
            action: {}
        )

        controller.set(shelfKey, for: .module("shelf"))
        controller.set(takenKey, for: .module("shelf"))

        #expect(controller.shortcut(for: .module("shelf")) == shelfKey)
        #expect(regs.first?.registered == shelfKey)
        #expect(controller.errorMessage(for: .module("shelf")) != nil)
    }

    @Test func disabledModuleStaysStoredButInertUntilReenabled() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var regs: [FakeHotKeyRegistration] = []
        var opened: [String] = []
        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf", "notes"],
            activeModules: ["shelf", "notes"],
            makeRegistration: { action in
                let reg = FakeHotKeyRegistration(action: action)
                regs.append(reg)
                return reg
            },
            action: {},
            moduleAction: { opened.append($0) }
        )

        let shelfKey = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        controller.set(shelfKey, for: .module("shelf"))
        #expect(regs.first?.registered == shelfKey)

        // Turning Shelf off unregisters its hotkey, but keeps the saved binding.
        controller.setActiveModules(["notes"])
        #expect(controller.shortcut(for: .module("shelf")) == shelfKey)
        #expect(defaults.data(forKey: "moduleShortcut.shelf") != nil)
        #expect(regs.first?.registered == nil)
        regs.first?.fire()
        #expect(opened.isEmpty)

        // Turning Shelf back on re-registers it.
        controller.setActiveModules(["shelf", "notes"])
        #expect(regs.first?.registered == shelfKey)
        regs.first?.fire()
        #expect(opened == ["shelf"])
    }

    @Test func disabledModuleShortcutDoesNotBlockActiveAssignment() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf", "notes"],
            activeModules: ["shelf", "notes"],
            makeRegistration: { FakeHotKeyRegistration(action: $0) },
            action: {}
        )

        let shortcut = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        controller.set(shortcut, for: .module("shelf"))
        controller.setActiveModules(["notes"])

        controller.set(shortcut, for: .module("notes"))

        #expect(controller.shortcut(for: .module("notes")) == shortcut)
        #expect(controller.errorMessage(for: .module("notes")) == nil)
    }

    @Test func reenabledModuleConflictNamesInternalOwner() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var registrations: [FakeHotKeyRegistration] = []
        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf", "notes"],
            activeModules: ["shelf", "notes"],
            makeRegistration: { action in
                let registration = FakeHotKeyRegistration(action: action)
                registrations.append(registration)
                return registration
            },
            action: {}
        )

        let shortcut = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        controller.set(shortcut, for: .module("shelf"))
        controller.setActiveModules(["notes"])
        controller.set(shortcut, for: .module("notes"))

        controller.setActiveModules(["shelf", "notes"])

        let message = try #require(controller.errorMessage(for: .module("shelf")))
        #expect(message.contains("Notes"))
        #expect(!message.contains("another app"))
        #expect(registrations[0].registered == nil)
        #expect(registrations[1].registered == shortcut)
    }

    @Test func simultaneouslyReenabledModulesKeepFirstConflictWinner() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let shortcut = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        let data = try JSONEncoder().encode(shortcut)
        defaults.set(data, forKey: "moduleShortcut.shelf")
        defaults.set(data, forKey: "moduleShortcut.notes")

        var registrations: [FakeHotKeyRegistration] = []
        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf", "notes"],
            activeModules: [],
            makeRegistration: { action in
                let registration = FakeHotKeyRegistration(action: action)
                registrations.append(registration)
                return registration
            },
            action: {}
        )

        controller.setActiveModules(["shelf", "notes"])

        #expect(controller.errorMessage(for: .module("shelf")) == nil)
        let message = try #require(controller.errorMessage(for: .module("notes")))
        #expect(message.contains("Shelf"))
        #expect(registrations.count == 1)
        #expect(registrations[0].registered == shortcut)
    }

    @Test func recordingPausesAllShortcutsAndResumesOnStop() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var regs: [FakeHotKeyRegistration] = []
        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf"],
            makeRegistration: { action in
                let reg = FakeHotKeyRegistration(action: action)
                regs.append(reg)
                return reg
            },
            action: {}
        )

        let toggleKey = try key(kVK_ANSI_N, modifiers: [.option, .command], label: "N")
        let shelfKey = try key(kVK_ANSI_1, modifiers: [.control, .command], label: "1")
        controller.set(toggleKey, for: .toggleNotch)
        controller.set(shelfKey, for: .module("shelf"))
        #expect(regs.allSatisfy { $0.registered != nil })

        controller.recordingTarget = .module("shelf")
        #expect(regs.allSatisfy { $0.registered == nil })

        controller.recordingTarget = nil
        #expect(regs.allSatisfy { $0.registered != nil })
    }

    @Test func ignoresUnknownModuleIDsOnLoad() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let oldKey = try key(kVK_ANSI_3, modifiers: [.control, .command], label: "3")
        defaults.set(try JSONEncoder().encode(oldKey), forKey: "moduleShortcut.removedModule")

        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf"],
            makeRegistration: { FakeHotKeyRegistration(action: $0) },
            action: {}
        )
        #expect(controller.shortcut(for: .module("removedModule")) == nil)
        #expect(controller.shortcut(for: .module("shelf")) == nil)
    }

    @Test func detectsCommandKAcrossActiveShortcuts() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = ShortcutController(
            defaults: defaults,
            knownModules: ["shelf"],
            activeModules: ["shelf"],
            makeRegistration: { FakeHotKeyRegistration(action: $0) },
            action: {}
        )
        let cmdK = try key(kVK_ANSI_K, modifiers: [.command], label: "K")
        #expect(!controller.usesCommandK)

        controller.set(cmdK, for: .module("shelf"))
        #expect(controller.usesCommandK)

        controller.setActiveModules([])
        #expect(!controller.usesCommandK)
    }
}
