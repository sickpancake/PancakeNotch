import AppKit
import SwiftUI
import Testing
@testable import PancakeNotch

@MainActor
struct CloudKeyFieldTests {
    @Observable fileprivate final class Form {
        var draft: String?
        var submitted: String?
    }

    private struct FormView: View {
        let form: Form

        var body: some View {
            if form.draft != nil {
                CloudKeyField(prompt: "Key", label: "Cloud account key",
                              text: Binding(get: { form.draft ?? "" }, set: { form.draft = $0 }),
                              isEnabled: true,
                              submit: { form.submitted = form.draft }, cancel: { form.draft = nil })
                    .styled()
            } else {
                Text("Connect")
            }
        }
    }

    @Test func reopenedFormAcceptsTypingReturnAndEscape() async throws {
        let form = Form()
        let panel = NSPanel(contentRect: CGRect(x: -30_000, y: -30_000, width: 400, height: 160),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: FormView(form: form))
        panel.contentView = hosting
        panel.orderFrontRegardless()
        defer {
            panel.orderOut(nil)
            panel.contentView = nil
        }

        func waitForFocus(_ focused: Bool) async throws {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(2)
            while ((panel.firstResponder as? NSTextView)?.isFieldEditor == true) != focused {
                try #require(clock.now < deadline, "Waiting for the secure field to \(focused ? "take" : "release") focus")
                try await Task.sleep(for: .milliseconds(10))
            }
        }

        func type(_ characters: String, code: UInt16) throws {
            let editor = try #require(panel.firstResponder as? NSTextView)
            try #require(editor.isFieldEditor)
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                       timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                                       characters: characters, charactersIgnoringModifiers: characters,
                                                       isARepeat: false, keyCode: code))
            editor.keyDown(with: event)
        }

        hosting.layoutSubtreeIfNeeded()
        form.draft = ""
        try await waitForFocus(true)
        try type("a", code: 0)
        #expect(form.draft == "a")

        form.draft = nil // Cancel button.
        try await waitForFocus(false)
        form.draft = ""
        try await waitForFocus(true)
        try type("b", code: 11)
        try type("\r", code: 36)
        #expect(form.submitted == "b")
        try type("\u{1b}", code: 53)
        #expect(form.draft == nil)
    }
}
