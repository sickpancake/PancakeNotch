import AppKit
import SwiftUI

/// One row of a `NotchMenuPanel`.
public struct NotchMenuEntry: Identifiable {
    public let id = UUID()
    public var title: String
    public var symbol: String?
    public var isDestructive: Bool
    public var isEnabled: Bool
    /// A small explanation under the row above, not a choice itself.
    public var isDetail: Bool
    /// A thin line above this row, grouping it with the ones below.
    public var startsGroup: Bool
    public let action: @MainActor () -> Void

    public init(
        title: String,
        symbol: String? = nil,
        isDestructive: Bool = false,
        isEnabled: Bool = true,
        isDetail: Bool = false,
        startsGroup: Bool = false,
        action: @escaping @MainActor () -> Void = {}
    ) {
        self.title = title
        self.symbol = symbol
        self.isDestructive = isDestructive
        self.isEnabled = isEnabled
        self.isDetail = isDetail
        self.startsGroup = startsGroup
        self.action = action
    }
}

/// A small black pop-up menu at the pointer, styled like the notch instead of the system menu.
///
/// It never takes keyboard focus: a local key monitor answers ↑ ↓ Return Esc while it's open.
/// A click anywhere else closes it (and still reaches what was clicked).
@MainActor
public final class NotchMenuPanel {
    private let panel: Panel
    private let model: Model
    private var monitors: [Any] = []
    private var appSwitchObserver: (any NSObjectProtocol)?
    private let onClose: () -> Void
    public private(set) var isOpen = true

    /// Shows a menu with its top-left corner at `point` (screen coordinates), kept on screen.
    public init(entries: [NotchMenuEntry], at point: CGPoint, label: String, onClose: @escaping () -> Void) {
        self.onClose = onClose
        model = Model(entries: entries, label: label)
        panel = Panel()
        // Default sizing options: with none, `fittingSize` is zero and the menu is invisible.
        let hosting = FirstClickHostingView(rootView: NotchMenuView(model: model).followsMotionSettings())
        let size = hosting.fittingSize
        hosting.frame = CGRect(origin: .zero, size: size)
        panel.contentView = hosting
        panel.setFrame(Self.frame(size: size, at: point), display: false)
        model.choose = { [weak self] entry in self?.choose(entry) }
        panel.orderFrontRegardless()

        // Clicks outside close the menu: in other apps (global) and in our other windows (local).
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.panel { self.close() }
            }
            return event
        }) { monitors.append(local) }
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let keyCode = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.isOpen else { return false }
                return self.handleKeyCode(keyCode, command: command)
            }
            return handled ? nil : event
        }) { monitors.append(keys) }
        // Switching apps (⌘Tab) closes it too, like a system menu.
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        NSAccessibility.post(element: hosting, notification: .created)
    }

    /// Keeps the menu fully on screen: below-right of the pointer, flipped when there's no room.
    private static func frame(size: CGSize, at point: CGPoint) -> CGRect {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let bounds = screen?.frame ?? CGRect(origin: .zero, size: CGSize(width: 10_000, height: 10_000))
        var origin = CGPoint(x: point.x + 2, y: point.y - size.height - 2)
        if origin.x + size.width > bounds.maxX - 4 { origin.x = point.x - size.width - 2 }
        if origin.y < bounds.minY + 4 { origin.y = point.y + 2 }
        origin.x = max(bounds.minX + 4, origin.x)
        return CGRect(origin: origin, size: size)
    }

    /// ↑ ↓ move the highlight, Return chooses, Esc closes. Other plain keys are the menu's too,
    /// so they don't act on what's underneath; ⌘ shortcuts still go through.
    public func handleKey(_ event: NSEvent) -> Bool {
        handleKeyCode(event.keyCode, command: event.modifierFlags.contains(.command))
    }

    private func handleKeyCode(_ keyCode: UInt16, command: Bool) -> Bool {
        switch keyCode {
        case 125: model.moveHighlight(by: 1)
        case 126: model.moveHighlight(by: -1)
        case 36, 76, 49: // Return, Enter, Space
            if let entry = model.highlighted { choose(entry) }
        case 53: close()
        default: return !command
        }
        return true
    }

    private func choose(_ entry: NotchMenuEntry) {
        guard entry.isEnabled else { return }
        close()
        // After the menu is gone, like a system menu.
        Task { @MainActor in entry.action() }
    }

    public func close() {
        guard isOpen else { return }
        isOpen = false
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        appSwitchObserver = nil
        panel.orderOut(nil)
        onClose()
    }

    // MARK: Model

    @MainActor
    @Observable
    final class Model {
        let entries: [NotchMenuEntry]
        let label: String
        var highlightedID: UUID?
        @ObservationIgnored var choose: (NotchMenuEntry) -> Void = { _ in }

        init(entries: [NotchMenuEntry], label: String) {
            self.entries = entries
            self.label = label
        }

        var highlighted: NotchMenuEntry? { entries.first { $0.id == highlightedID } }

        func moveHighlight(by step: Int) {
            let choices = entries.filter(\.isEnabled)
            guard !choices.isEmpty else { return }
            let current = choices.firstIndex { $0.id == highlightedID }
            let next = current.map { ($0 + step + choices.count) % choices.count } ?? (step > 0 ? 0 : choices.count - 1)
            highlightedID = choices[next].id
        }
    }

    /// Borderless, transparent, never key: above the notch, on every Space.
    private final class Panel: NSPanel {
        init() {
            super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            isFloatingPanel = true
            level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
            collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
            isOpaque = false
            backgroundColor = .clear
            hasShadow = true
            isReleasedWhenClosed = false
            hidesOnDeactivate = false
            animationBehavior = .none
            appearance = NSAppearance(named: .darkAqua)
        }

        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// The panel is never key, so the first click must already act.
    private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// The menu's look: black rounded card, white SF Symbols and labels, gray highlight (ADR-0029).
struct NotchMenuView: View {
    let model: NotchMenuPanel.Model

    private var showsSymbols: Bool { model.entries.contains { $0.symbol != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.entries) { entry in
                if entry.startsGroup {
                    Rectangle()
                        .fill(.white.opacity(0.12))
                        .frame(height: 1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .accessibilityHidden(true)
                }
                row(entry)
            }
        }
        .padding(5)
        .frame(minWidth: 180, alignment: .leading)
        .fixedSize()
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.black)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(Text(model.label))
    }

    @ViewBuilder
    private func row(_ entry: NotchMenuEntry) -> some View {
        let content = rowContent(entry)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(entry.title))
        if entry.isEnabled {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.choose(entry) }
        } else {
            content.accessibilityAddTraits(.isStaticText)
        }
    }

    private func rowContent(_ entry: NotchMenuEntry) -> some View {
        let isHighlighted = entry.isEnabled && model.highlightedID == entry.id
        return HStack(spacing: 8) {
            if showsSymbols {
                Group {
                    if let symbol = entry.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 12, weight: .medium))
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 16)
                .accessibilityHidden(true)
            }
            Text(entry.title)
                .font(.system(size: entry.isDetail ? 10.5 : 13, weight: entry.isDetail ? .medium : .regular))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white.opacity(opacity(for: entry, highlighted: isHighlighted)))
        .padding(.horizontal, 8)
        .frame(height: entry.isDetail ? 17 : 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(.white.opacity(isHighlighted ? 0.18 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            guard entry.isEnabled else { return }
            if hovering {
                model.highlightedID = entry.id
            } else if model.highlightedID == entry.id {
                model.highlightedID = nil
            }
        }
        .onTapGesture {
            if entry.isEnabled { model.choose(entry) }
        }
    }

    private func opacity(for entry: NotchMenuEntry, highlighted: Bool) -> Double {
        if !entry.isEnabled { return entry.isDetail ? 0.45 : 0.38 }
        if highlighted { return 1 }
        return entry.isDestructive ? 0.75 : 1
    }
}
