import AppKit
import SwiftUI

// MARK: The sidebar's box

/// The search box at the top of the sidebar. It looks like a search field and opens the search over the
/// window, the same as ⌘K (ADR-0047).
struct SidebarSearchButton: View {
    let open: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: open) {
            // Same columns as the sidebar rows, so the icon and word line up with theirs.
            HStack(spacing: SidebarRow.iconSpacing) {
                Image(systemName: "magnifyingglass")
                    .font(.app(size: 13, weight: .medium))
                    .frame(width: SidebarRow.iconWidth)
                    .accessibilityHidden(true)
                Text("Search")
                    .font(.app(size: 13.5, weight: .medium))
                Spacer(minLength: 4)
                Text("⌘K")
                    .font(.app(size: 11.5, weight: .medium))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(isHovered ? AppPalette.secondaryText : AppPalette.tertiaryText)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.black, in: .rect(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isHovered ? AppPalette.hairlineStrong : AppPalette.hairline))
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .help(Text("Search PancakeNotch (⌘K)"))
        .accessibilityLabel(Text("Search PancakeNotch"))
        .accessibilityHint(Text("Finds pages, modules, settings, lessons and Help. Shortcut: Command-K."))
    }
}

// MARK: The search over the window

/// The page dims and the search sits a little above the middle of the window. A click on the dimmed page
/// closes it, like Esc.
struct AppSearchOverlay: View {
    let context: AppContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let search = context.navigation.search
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                if search.isOpen {
                    Color.black.opacity(0.5)
                        .contentShape(Rectangle())
                        .onTapGesture { search.close() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
                if search.isOpen {
                    AppSearchPanel(context: context)
                        // The top stays put while the results grow and shrink below it.
                        .padding(.top, max(40, (geometry.size.height - AppSearchPanel.tallest) * 0.35))
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .allowsHitTesting(search.isOpen)
        .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.2), value: search.isOpen)
    }
}

extension AppSearch {
    /// Posts the result count once typing pauses. Returns what it posted, or nil when cancelled or closed.
    @discardableResult
    func announceResultsAfterPause(debounce: Duration = .milliseconds(500)) async -> String? {
        guard isOpen, !query.isEmpty else { return nil }
        do { try await Task.sleep(for: debounce) } catch { return nil }
        // The panel outlives close for its exit transition, so check the state after the wait.
        guard !Task.isCancelled, isOpen, !query.isEmpty else { return nil }
        let count = results.count
        let announcement = count == 0
            ? String(localized: "No results")
            : count == 1 ? String(localized: "1 result")
            : String(localized: "\(count) results")
        AccessibilityNotification.Announcement(announcement).post()
        return announcement
    }
}

/// The field, the results in groups and the keys that work. Before anything is typed it shows the recent
/// picks and the pages.
struct AppSearchPanel: View {
    let context: AppContext
    @State private var listHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 580
    /// The list scrolls past this, so the whole search fits the smallest window (600 high).
    static let listCap: CGFloat = 372
    static var tallest: CGFloat { 54 + listCap + 38 }

    private var search: AppSearch { context.navigation.search }

    var body: some View {
        @Bindable var search = search
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(AppPalette.secondaryText)
                    .accessibilityHidden(true)
                AppSearchField(
                    text: $search.query,
                    placeholder: String(localized: "Search settings, modules, lessons and Help"),
                    onMove: { search.move($0) },
                    onSubmit: { if let item = search.selected { choose(item) } },
                    onEscape: { search.escape() }
                )
                if !search.query.isEmpty {
                    Button { search.query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(AppPalette.tertiaryText)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(Text("Clear Search"))
                    .accessibilityLabel(Text("Clear Search"))
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 54)
            .animation(.easeOut(duration: 0.15), value: search.query.isEmpty)

            AppPalette.hairline.frame(height: 1)
            if search.results.isEmpty {
                noResults
            } else {
                list
            }
            AppPalette.hairline.frame(height: 1)
            footer
        }
        .frame(width: Self.width)
        // Matte black like the notch: no glass sheen, just a hairline edge against the dimmed page.
        .background(Color.black, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppPalette.hairlineStrong))
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 32, y: 14)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(Text("Search"))
        .task(id: search.query) {
            // Once typing pauses, not on every keystroke: each new letter cancels the wait.
            let search = context.navigation.search
            await search.announceResultsAfterPause()
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(search.groups) { group in
                        SectionLabel(title: group.title)
                            .padding(.horizontal, 10)
                            .padding(.top, group == search.groups.first ? 4 : 14)
                            .padding(.bottom, 6)
                        ForEach(group.items) { item in
                            row(item)
                        }
                    }
                }
                .padding(8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // The first reading only sizes the list; later ones ease, so the panel doesn't jump.
                    withAnimation(listHeight == 0 || reduceMotion ? nil : .easeInOut(duration: 0.15)) { listHeight = height }
                }
            }
            .frame(height: min(max(listHeight, 1), Self.listCap))
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: search.selection) { _, _ in
                if let id = search.selected?.id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ item: AppSearchItem) -> some View {
        let isSelected = item == search.selected
        let isOff = item.moduleID.map { !context.isEnabled($0) } ?? false
        let trail = item.breadcrumb.joined(separator: " › ")
        let detail = item.keys.map { "\(trail), \($0)" } ?? trail
        return Button { choose(item) } label: {
            HStack(spacing: 11) {
                Image(systemName: item.symbol)
                    .font(.app(size: 13, weight: .medium))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(item.title)
                            .font(.app(size: 13.5, weight: .medium))
                            .lineLimit(1)
                        if isOff {
                            Text("Off", comment: "A search result in a module that's switched off")
                                .font(.app(size: 11, weight: .semibold))
                                .foregroundStyle(AppPalette.tertiaryText)
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .overlay(PillOutline(color: AppPalette.hairlineStrong))
                        }
                    }
                    Text(trail)
                        .font(.app(size: 11.5))
                        .foregroundStyle(AppPalette.tertiaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                if let keys = item.keys {
                    Text(keys)
                        .font(.app(size: 12, weight: .medium))
                        .foregroundStyle(AppPalette.tertiaryText)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isSelected ? AppPalette.primaryText : AppPalette.secondaryText)
            .padding(.horizontal, 10)
            .frame(height: 46)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(AppPalette.selection)
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AppPalette.hairline))
                }
            }
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .id(item.id)
        .onHover { if $0 { search.highlight(item) } }
        .accessibilityLabel(Text(isOff
            ? String(localized: "\(item.title), \(detail), off", comment: "A search result: its name, where it is, and that its module is off")
            : String(localized: "\(item.title), \(detail)", comment: "A search result: its name and where it is")))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(Text(isOff ? "Opens its module's card, where you can turn it on." : "Goes there."))
    }

    private var noResults: some View {
        VStack(spacing: 6) {
            Text("No results for “\(search.query.trimmingCharacters(in: .whitespaces))”")
                .font(.app(size: 13.5, weight: .semibold))
                .lineLimit(1)
            Text("Try another word, like music, battery or shortcut.")
                .font(.app(size: 12.5))
                .foregroundStyle(AppPalette.secondaryText)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, minHeight: 110)
        .transition(.opacity)
    }

    private var footer: some View {
        HStack(spacing: 18) {
            if !search.results.isEmpty {
                hint(["↑", "↓"], String(localized: "Move", comment: "Search keys: the arrows move the highlight"))
                hint(["↩"], String(localized: "Open", comment: "Search keys: Return goes to the highlighted result"))
            }
            // Esc clears the words first, so it says what it'll do next.
            hint(["esc"], search.query.isEmpty ? String(localized: "Close", comment: "Search keys: Esc closes the search")
                : String(localized: "Clear", comment: "Search keys: Esc clears the typed words"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(search.results.isEmpty
            ? (search.query.isEmpty ? Text("Escape closes.") : Text("Escape clears the search."))
            : (search.query.isEmpty ? Text("Up and Down arrows move, Return opens, Escape closes.")
                : Text("Up and Down arrows move, Return opens, Escape clears the search.")))
    }

    private func hint(_ keys: [String], _ label: String) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(keys, id: \.self) { Keycap(label: $0) }
            }
            .scaleEffect(0.84)
            Text(label)
                .font(.app(size: 12))
                .foregroundStyle(AppPalette.tertiaryText)
        }
    }

    private func choose(_ item: AppSearchItem) {
        _ = search.choose(item)
        context.navigation.go(to: item.landing(isOn: context.isEnabled), isOn: context.isEnabled)
    }
}

// MARK: The field

/// The search's text field. AppKit rather than a SwiftUI `TextField`, so ↑ and ↓ (and ⌃N, ⌃P), Return and Esc
/// reach the search instead of the field editor, which would move the caret.
struct AppSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onMove: (Int) -> Void
    let onSubmit: () -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let font = NSFont(descriptor: NSFont.systemFont(ofSize: 16).fontDescriptor.withDesign(.rounded) ?? NSFont.systemFont(ofSize: 16).fontDescriptor,
                          size: 16) ?? .systemFont(ofSize: 16)
        let field = NSTextField()
        field.stringValue = text
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = .white
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.46), .font: font]
        )
        field.setAccessibilityLabel(String(localized: "Search PancakeNotch"))
        field.setAccessibilityHelp(String(localized: "Type a name or a word like music. Up and Down move through the results, Return goes there, Escape clears the search and then closes it."))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        // It joins the window a moment after it's made: type straight away once it's in.
        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        // Leave the field editor alone while it's typing the same words (it would lose the caret).
        if field.stringValue != text { field.stringValue = text }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AppSearchField

        init(_ parent: AppSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            if parent.text != field.stringValue { parent.text = field.stringValue }
        }

        /// The keys the search uses; everything else edits the words as usual.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): parent.onEscape()
            default: return false
            }
            return true
        }
    }
}

// MARK: Landing on a result

extension View {
    /// Marks what a search result points at (ADR-0047): when it's picked, this scrolls into view in its page
    /// or settings sheet and lights up for a moment. `scrolls: false` when the page scrolls to it itself.
    /// A negative `inset` draws the light around a card rather than inside a row.
    func searchTarget(_ id: String, scrolls: Bool = true, cornerRadius: CGFloat = 12, inset: CGFloat = 4) -> some View {
        modifier(SearchTargetMark(id: id, scrolls: scrolls, cornerRadius: cornerRadius, inset: inset))
    }
}

private struct SearchTargetMark: ViewModifier {
    let id: String
    let scrolls: Bool
    let cornerRadius: CGFloat
    let inset: CGFloat
    @Environment(AppNavigation.self) private var navigation: AppNavigation?
    @Environment(\.revealInSettings) private var reveal
    @State private var flashes = 0

    func body(content: Content) -> some View {
        content
            .id(id)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppPalette.selection)
                    .strokeBorder(AppPalette.hairlineStrong)
                    .padding(inset)
                    .phaseAnimator(SearchFlash.allCases, trigger: flashes) { light, phase in
                        light.opacity(phase == .off ? 0 : 1)
                    } animation: { $0.animation }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onAppear(perform: arrive)
            .onChange(of: navigation?.targetRequest) { _, _ in arrive() }
    }

    private func arrive() {
        guard let navigation, navigation.claim(id) else { return }
        if scrolls { reveal?(id) }
        flashes += 1
    }
}

/// The light on what a search took you to: up quickly, held long enough for the eye to land, then fading.
/// Only its opacity changes, so it's the same with Reduce Motion.
private enum SearchFlash: CaseIterable {
    case off, on, held

    /// The animation into each phase; `off` is the fade at the end.
    var animation: Animation {
        switch self {
        case .off: .easeOut(duration: 0.9)
        case .on: .easeOut(duration: 0.2)
        case .held: .linear(duration: 0.9)
        }
    }
}
