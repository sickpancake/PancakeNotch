import Foundation
import Testing

struct DisconnectConfirmationTests {
    @Test func usageHubFormUsesMonochromeControls() throws {
        let usageHubs = try source("UsageHubSettings.swift")
        #expect(usageHubs.contains("MonochromeDropdown"))
        #expect(usageHubs.contains(".textFieldStyle(.plain)"))
        #expect(!usageHubs.contains("Picker(String(localized: \"Source type\")"))
    }

    @Test func hubAccountDisconnectRowsAnnounceAndHintTheSecondClick() throws {
        let usageView = try source("AIUsageHubsView.swift", folder: "Sources/ModuleAgents")
        #expect(usageView.contains("AccessibilityNotification.Announcement"))
        #expect(usageView.contains("Click again to remove this account from the hub."))
        #expect(usageView.contains("Asks once more first."))
    }

    @Test func armedDisconnectRowsAnnounceAndHintTheSecondClick() throws {
        let usageHubs = try source("UsageHubSettings.swift")
        #expect(usageHubs.contains("AccessibilityNotification.Announcement"))
        #expect(usageHubs.contains(".accessibilityHint(Text(confirming"))
        #expect(usageHubs.contains("Click again to remove this hub"))
        #expect(usageHubs.contains("Asks once more first."))

        let cloudRows = try source("AgentsModuleCards.swift")
        #expect(cloudRows.components(separatedBy: "AccessibilityNotification.Announcement").count - 1 >= 2)
        #expect(cloudRows.components(separatedBy: ".accessibilityHint(Text(confirmingDisconnect").count - 1 >= 2)
        #expect(cloudRows.contains("Click again to remove the token from the Keychain."))
        #expect(cloudRows.contains("Click again to remove the key from the Keychain."))
        #expect(cloudRows.contains("Asks once more first."))
    }

    private func source(_ file: String, folder: String = "Sources/PancakeNotch/AppWindow") throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: folder, directoryHint: .isDirectory).appending(path: file), encoding: .utf8)
    }
}
