import AppKit
import HotKey
import SwiftUI

/// Click, then press a key combination. Esc cancels; Delete clears.
struct ShortcutRecorder: View {
    let controller: ShortcutController
    var target: ShortcutTarget = .toggleNotch
    var accessibilityLabel: String = String(localized: "Open and close the notch shortcut")
    /// Set while recording when a key press can't be a shortcut, to explain why.
    @Binding var hint: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monitor: Any?
    @State private var clickMonitor: Any?
    /// When a click stopped recording: a click on the box itself then mustn't start it again.
    @State private var stoppedByClick: Date?
    @State private var isHovered = false

    private var isRecording: Bool { controller.isRecording(target) }
    private var shortcut: HotKey? { controller.shortcut(for: target) }
    private var canClear: Bool { shortcut != nil && !isRecording }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if canClear {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        controller.set(nil, for: target)
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.app(size: 14))
                        .foregroundStyle(AppPalette.secondaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help(Text(clearAccessibilityLabel))
                .accessibilityLabel(Text(clearAccessibilityLabel))
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85)))
            }

            Button(action: toggleRecording) {
                field
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityValue(Text(accessibilityValue))
            .accessibilityHint(Text(isRecording
                ? String(localized: "Press the keys you want, or Esc to cancel.")
                : String(localized: "Records a new shortcut.")))
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: canClear)
        .onDisappear(perform: stopRecording)
        .onChange(of: controller.recordingTarget) { _, active in
            if active != target, monitor != nil || clickMonitor != nil {
                removeMonitors()
            }
        }
        // Leaving the window (another app, another window) stops listening too.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if isRecording { stopRecording() }
        }
    }

    private var field: some View {
        HStack(alignment: .center, spacing: 4) {
            if isRecording {
                RecordingDot()
                Text("Type shortcut…")
                    .font(.app(size: 13, weight: .medium))
                    .foregroundStyle(AppPalette.secondaryText)
            } else if let shortcut {
                ForEach(Array(shortcut.keyCaps.enumerated()), id: \.offset) { _, key in
                    Keycap(label: key)
                }
            } else {
                Text("Record Shortcut")
                    .font(.app(size: 13, weight: .semibold))
            }
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 150, minHeight: 36, alignment: .center)
        .background(isHovered && !isRecording ? AppPalette.selection : AppPalette.hover,
                    in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isRecording ? AppPalette.ink : AppPalette.hairlineStrong,
                              lineWidth: isRecording ? 1.5 : 1)
        }
        .contentShape(.rect(cornerRadius: 10))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isRecording)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: shortcut)
    }

    var clearAccessibilityLabel: String {
        String(localized: "Clear \(accessibilityLabel)")
    }

    private var accessibilityValue: String {
        if isRecording { return String(localized: "Recording") }
        return shortcut?.displayString ?? String(localized: "Not set")
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else if let stoppedByClick, Date().timeIntervalSince(stoppedByClick) < 0.6 {
            // This click already stopped recording on its way down.
            self.stoppedByClick = nil
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        hint = nil
        stoppedByClick = nil
        controller.recordingTarget = target
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) }
            return nil
        }
        // Clicking anywhere else stops listening, so a later key press can't become the shortcut.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            MainActor.assumeIsolated {
                hint = nil
                stopRecording()
                stoppedByClick = Date()
            }
            return event
        }
    }

    private func stopRecording() {
        removeMonitors()
        if controller.recordingTarget == target {
            controller.recordingTarget = nil
        }
    }

    private func removeMonitors() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        monitor = nil
        clickMonitor = nil
    }

    private func handle(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
        switch Int(event.keyCode) {
        case 53 where modifiers.isEmpty: // Esc
            hint = nil
            stopRecording()
        case 51 where modifiers.isEmpty, 117 where modifiers.isEmpty: // Delete, Forward Delete
            hint = nil
            stopRecording()
            controller.set(nil, for: target)
        default:
            guard let hotKey = HotKey(event: event) else {
                hint = String(localized: "Include ⌘, ⌥ or ⌃ (or use a function key).")
                return
            }
            guard !hotKey.isReservedBySystem else {
                hint = String(localized: "\(hotKey.displayString) is a system shortcut. Try another, like ⌥⌘N.")
                return
            }
            hint = nil
            stopRecording()
            controller.set(hotKey, for: target)
        }
    }
}

/// A dot that gently pulses while recording; it stays still with Reduce Motion.
private struct RecordingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        Circle()
            .fill(AppPalette.ink)
            .frame(width: 7, height: 7)
            .opacity(isDimmed ? 0.25 : 1)
            .padding(.trailing, 2)
            .onAppear { pulse(!reduceMotion) }
            // Reduce Motion switched while recording: stop (or start) the pulse.
            .onChange(of: reduceMotion) { _, reduced in pulse(!reduced) }
            .accessibilityHidden(true)
    }

    private func pulse(_ pulses: Bool) {
        guard pulses else {
            // A plain change replaces the repeating animation, so the dot settles fully lit.
            withTransaction(Transaction(animation: nil)) { isDimmed = false }
            return
        }
        withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
            isDimmed = true
        }
    }
}

extension HotKey {
    /// "⌥⌘N" as separate keys: ["⌥", "⌘", "N"].
    var keyCaps: [String] {
        let flags = modifierFlags
        var keys: [String] = []
        if flags.contains(.control) { keys.append("⌃") }
        if flags.contains(.option) { keys.append("⌥") }
        if flags.contains(.shift) { keys.append("⇧") }
        if flags.contains(.command) { keys.append("⌘") }
        return keys + [keyLabel]
    }
}
