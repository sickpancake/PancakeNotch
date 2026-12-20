import SwiftUI
import Testing
@testable import PancakeNotch

@MainActor
struct ShortcutRecorderTests {
    @Test func clearButtonAccessibilityLabelNamesTarget() throws {
        let suite = "PancakeNotch.ShortcutRecorderTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = ShortcutController(defaults: defaults, knownModules: [], action: {})

        let recorder = ShortcutRecorder(
            controller: controller,
            target: .module("shelf"),
            accessibilityLabel: "Shelf shortcut",
            hint: .constant(nil)
        )

        #expect(recorder.clearAccessibilityLabel == "Clear Shelf shortcut")
    }
}
