import Foundation
import Testing

struct DisconnectConfirmationTests {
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

    private func source(_ file: String) throws -> String {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/PancakeNotch/AppWindow", directoryHint: .isDirectory)
        return try String(contentsOf: folder.appending(path: file), encoding: .utf8)
    }
}
