import AppKit
import SwiftUI

/// A module card's "Settings" row: opens the module's settings in a sheet over the window.
struct ModuleSettingsButton<Rows: View>: View {
    let title: String
    let symbol: String
    @Binding var isPresented: Bool
    @ViewBuilder let rows: Rows
    @Environment(\.settingsSheetInline) private var inline
    @Environment(AppNavigation.self) private var navigation: AppNavigation?

    var body: some View {
        VStack(spacing: 0) {
            Button { isPresented = true } label: {
                HStack {
                    Text("Settings")
                        .font(.app(size: 13.5, weight: .semibold))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.secondaryText)
                }
                .padding(.horizontal, AppMetrics.cardInset)
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(String(localized: "\(title) settings")))
            .accessibilityHint(Text("Opens the settings over this page."))
            // Off-screen pictures can't capture a sheet, so they draw it under the row instead.
            if inline && isPresented {
                ModuleSettingsSheet(title: title, symbol: symbol, close: {}) { rows }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding([.horizontal, .bottom], AppMetrics.cardInset)
            }
        }
        .sheet(isPresented: inline ? .constant(false) : $isPresented) {
            ModuleSettingsSheet(title: title, symbol: symbol, close: { isPresented = false }) { rows }
                // A sheet is its own window: hand it the navigation, so a searched-for row lights up there too.
                .environment(navigation)
        }
        // Switched off from the notch while open: don't pop back up when it's switched on again.
        .onDisappear { isPresented = false }
    }
}

/// A module's settings in a sheet: its symbol and name with Done, then its rows, scrolling when long.
struct ModuleSettingsSheet<Rows: View>: View {
    let title: String
    let symbol: String
    let close: () -> Void
    @ViewBuilder let rows: Rows
    @State private var rowsHeight: CGFloat = 0
    /// A row's own form is open and takes Esc (`settingsFormOwnsEscape`).
    @State private var formOwnsEscape = false
    /// Watches for clicks outside the sheet while it's open.
    @State private var clickOutside: Any?
    @Environment(\.settingsSheetInline) private var inline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The page column's width, so rows wrap the way they did in the card.
    static var width: CGFloat { 680 }
    /// shortcut: a fixed cap that fits the smallest window (600 high); make it follow the window if it feels short.
    static var tallestRows: CGFloat { 470 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.app(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(AppPalette.selection, in: .rect(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(String(localized: "\(title) settings"))
                    .font(.app(size: 18, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(String(localized: "Done"), action: close)
                    .buttonStyle(ProminentPillButtonStyle())
                    // Esc closes it too, unless a form in the rows is open: then Esc cancels that form.
                    .keyboardShortcut(formOwnsEscape ? nil : .cancelAction)
                    // Rebuild the button when ownership changes; updating the shortcut in place
                    // can leave Esc registered.
                    .id(formOwnsEscape)
            }
            .padding(AppMetrics.cardInset)
            AppPalette.hairline.frame(height: 1)
            if inline {
                rows.padding(.vertical, 4) // the page around it already scrolls
            } else {
                scrollingRows
            }
        }
        .frame(width: inline ? nil : Self.width)
        .background(AppPalette.background)
        .appControlStyle()
        .followsMotionSettings() // A sheet is its own window.
        .onPreferenceChange(SettingsFormOwnsEscapeKey.self) { owns in
            // Delivered on the main thread; the closure is @Sendable in the macOS 15 SDK.
            MainActor.assumeIsolated { formOwnsEscape = owns }
        }
        .onAppear {
            guard !inline else { return }
            clickOutside = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                let window = event.window
                let closed = MainActor.assumeIsolated {
                    // A click on the window behind (the one holding the sheet) closes it and goes no further.
                    // Not while a folder picker or alert is up: that click belongs to them.
                    guard NSApp.modalWindow == nil, window?.attachedSheet != nil else { return false }
                    close()
                    return true
                }
                return closed ? nil : event
            }
        }
        .onDisappear {
            if let clickOutside { NSEvent.removeMonitor(clickOutside) }
            clickOutside = nil
        }
    }

    /// The rows at their own height, up to `tallestRows`, then they scroll.
    private var scrollingRows: some View {
        ScrollViewReader { proxy in
            ScrollView {
                rows
                    .padding(.vertical, 4)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        // The first reading only sizes the sheet: animating it from 0 swept the rows in from blank.
                        withAnimation(rowsHeight == 0 ? nil : .easeInOut(duration: reduceMotion ? 0.15 : 0.25)) {
                            rowsHeight = height
                        }
                    }
            }
            .frame(height: min(rowsHeight, Self.tallestRows))
            .environment(\.revealInSettings) { id in
                // Once the new row is in the layout, so the scroll lands on it.
                Task { @MainActor in
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }
}

// Plain keys rather than `@Entry`: that macro's plugin ships only with Xcode (AGENTS.md).
private struct SettingsSheetInlineKey: EnvironmentKey {
    static let defaultValue = false
}

/// True while a row's own form is open, so the settings sheet's Done leaves Esc to it.
struct SettingsFormOwnsEscapeKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    /// Tells the settings sheet around this view that it handles Esc itself while `owns` (a form being filled in).
    func settingsFormOwnsEscape(_ owns: Bool) -> some View {
        preference(key: SettingsFormOwnsEscapeKey.self, value: owns)
    }
}

private struct RevealInSettingsKey: EnvironmentKey {
    static let defaultValue: (@MainActor (String) -> Void)? = nil
}

extension EnvironmentValues {
    /// Snapshots draw module settings inside their card, since a sheet can't be captured off-screen.
    var settingsSheetInline: Bool {
        get { self[SettingsSheetInlineKey.self] }
        set { self[SettingsSheetInlineKey.self] = newValue }
    }

    /// Scrolls the page or settings sheet around a view to the view with this id (a key field that just
    /// appeared, a search result).
    var revealInSettings: (@MainActor (String) -> Void)? {
        get { self[RevealInSettingsKey.self] }
        set { self[RevealInSettingsKey.self] = newValue }
    }
}
