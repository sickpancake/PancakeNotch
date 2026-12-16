import AppKit
import Foundation
import KeepAwakeCore
import Testing
@testable import PancakeNotch

@MainActor
struct MenuBarControllerTests {
    @Test func settingsSitsDirectlyBelowOpenAndInvokesOpenSettings() throws {
        _ = NSApplication.shared
        let suite = "PancakeNotch.MenuBarControllerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = Preferences(defaults: defaults)
        let updates = Updates(snapshotPendingVersion: nil, lastCheck: nil)
        let keepAwake = KeepAwakeCenter(settings: KeepAwakeSettings(defaults: defaults), isPractice: true)

        var openAppCount = 0
        var openSettingsCount = 0
        let controller = MenuBarController(
            preferences: preferences,
            updates: updates,
            keepAwake: keepAwake,
            openApp: { openAppCount += 1 },
            openSettings: { openSettingsCount += 1 }
        )

        let menu = controller.makeMenu()
        #expect(menu.items.count >= 3)
        #expect(menu.items[0].title == String(localized: "Open PancakeNotch"))
        #expect(menu.items[1].title == String(localized: "Settings…"))
        #expect(menu.items[1].keyEquivalent == ",")

        menu.performActionForItem(at: 1)
        #expect(openSettingsCount == 1)
        #expect(openAppCount == 0)

        menu.performActionForItem(at: 0)
        #expect(openAppCount == 1)
        #expect(openSettingsCount == 1)
    }

    @Test func settingsRemainsAvailableWhenNotchIsTurnedOff() throws {
        _ = NSApplication.shared
        let suite = "PancakeNotch.MenuBarControllerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = Preferences(defaults: defaults)
        preferences.notchEnabled = false
        let updates = Updates(snapshotPendingVersion: nil, lastCheck: nil)
        let keepAwake = KeepAwakeCenter(settings: KeepAwakeSettings(defaults: defaults), isPractice: true)

        var openSettingsCount = 0
        let controller = MenuBarController(
            preferences: preferences,
            updates: updates,
            keepAwake: keepAwake,
            openApp: {},
            openSettings: { openSettingsCount += 1 }
        )

        let menu = controller.makeMenu()
        controller.menuNeedsUpdate(menu)

        let settings = menu.items[1]
        #expect(settings.title == String(localized: "Settings…"))
        #expect(!settings.isHidden)
        #expect(settings.isEnabled)
        #expect(menu.items[2].title == String(localized: "Turn Notch On"))

        menu.performActionForItem(at: 1)
        #expect(openSettingsCount == 1)
    }
}
