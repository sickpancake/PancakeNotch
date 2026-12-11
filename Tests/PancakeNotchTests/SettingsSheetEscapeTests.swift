import AppKit
import SwiftUI
import Testing
@testable import PancakeNotch

@MainActor
@Suite(.serialized)
struct SettingsSheetEscapeTests {
    @Observable final class Model {
        var formOpen = true
        var cancelled = 0
        var closed = 0
        var setting = "Never"
    }

    final class FieldBox {
        weak var field: NSTextField?
    }

    private struct NativeField: NSViewRepresentable {
        let box: FieldBox

        func makeNSView(context: Context) -> NSTextField {
            let field = NSTextField()
            field.placeholderString = "Beside the closed notch"
            box.field = field
            return field
        }

        func updateNSView(_ field: NSTextField, context: Context) {}
    }

    private struct Probe: View {
        let model: Model
        let fieldBox: FieldBox

        var body: some View {
            ModuleSettingsSheet(title: "AI Usage", symbol: "sparkles", close: { model.closed += 1 }) {
                HairlineRows {
                    Text(model.setting)
                    NativeField(box: fieldBox)
                        .frame(height: 24)
                    if model.formOpen {
                        HStack {
                            Text("Usage hub form")
                            Button("Cancel") {
                                if model.formOpen {
                                    model.cancelled += 1
                                    model.formOpen = false
                                }
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                        .settingsFormOwnsEscape(true)
                    }
                }
                .padding()
            }
        }
    }

    private func makePanel(_ model: Model, _ fieldBox: FieldBox) -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(x: -30_000, y: -30_000, width: 680, height: 300),
                            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: Probe(model: model, fieldBox: fieldBox))
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return panel
    }

    private func escape(in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                      timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                      characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                      isARepeat: false, keyCode: 53))
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    @Test func escapeCancelsAnOpenFormEvenWhenAnotherControlHasFocus() async throws {
        let model = Model()
        let fieldBox = FieldBox()
        let panel = makePanel(model, fieldBox)
        defer {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        try await settle()
        let field = try #require(fieldBox.field)
        #expect(panel.makeFirstResponder(field))
        #expect(!(panel.firstResponder is NSPanel))

        // The nearby settings control changing re-renders the rows while the form stays open.
        model.setting = "Always"
        try await settle()
        #expect(panel.performKeyEquivalent(with: try escape(in: panel)))
        #expect(model.cancelled == 1)
        #expect(model.closed == 0)
        #expect(!model.formOpen)

        try await settle()
        #expect(panel.performKeyEquivalent(with: try escape(in: panel)))
        #expect(model.cancelled == 1)
        #expect(model.closed == 1)
    }
}
