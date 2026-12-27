import AppKit
import SwiftUI

/// The top-left corner of the open notch: how you move between places (ADR-0010, ADR-0042, ADR-0045). It
/// reads as a map: the Library and Home, then a tab per favorite module (or every module, with tabs only),
/// and swipes and ←/→ walk it in that order. With the "Home" navigation choice it shows the current module's
/// name, which opens Home, beside the Library button.
struct NotchModuleBar: View {
    let model: NotchViewModel
    /// The selection capsule glides between the bar's buttons and the tab beside the camera.
    let highlight: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isMenuHovered = false
    /// The button the pointer rests on, and the one whose tip shows (after a short rest, like a tooltip).
    @State private var hoveredTip: String?
    @State private var shownTip: String?
    @State private var tipTask: Task<Void, Never>?

    static let homeTip = NotchViewModel.homeTip
    static let libraryTip = NotchViewModel.libraryTip
    /// From a button's bottom edge to its tip.
    static let tipGap: CGFloat = 6

    /// From the notch body's left edge to the first button.
    static let leadingInset: CGFloat = 16
    /// The widest a button gets: with few tabs they stay close together instead of spreading out.
    static let buttonSize = CGSize(width: 24, height: 22)
    static let spacing: CGFloat = 2
    /// The hairline between the places (Library, Home) and the tabs, with its margins.
    static let dividerWidth: CGFloat = 9
    /// Room left after the bar before a module's own header content.
    static let trailingGap: CGFloat = 10
    static let titleFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    static let minButtonWidth: CGFloat = 22
    /// From the camera's right edge to the tab beside it, and after it to the module's own controls.
    static let visitingGap: CGFloat = 10
    static let visitingTrailingGap: CGFloat = 8

    /// The tab beside the camera: the module's icon and name.
    static func visitingTabWidth(title: String) -> CGFloat {
        let text = (title as NSString).size(withAttributes: [.font: titleFont]).width
        return 8 + 14 + 5 + ceil(text) + 9
    }

    /// The room the tab beside the camera takes on the band's right side.
    static func visitingTabRoom(title: String) -> CGFloat { visitingGap + visitingTabWidth(title: title) + visitingTrailingGap }

    @MainActor struct VisitingTab {
        let width: CGFloat
        let leading: CGFloat
        let reserved: CGFloat

        init(title: String, layout: NotchLayout) {
            let body = layout.bodySize(for: .expanded)
            let ideal = visitingTabWidth(title: title)
            if layout.isPreview {
                width = min(ideal, layout.bandCenterWidth)
                leading = (body.width - width) / 2
                reserved = 0
            } else {
                width = ideal
                leading = (body.width + layout.bandCenterWidth) / 2 + visitingGap
                reserved = visitingTabRoom(title: title)
            }
        }
    }

    static func moduleLayout(_ layout: NotchLayout, tab: VisitingTab?) -> NotchLayout {
        guard layout.isPreview else { return layout }
        var layout = layout
        layout.previewTitleWidth = tab.map { $0.width + 2 * visitingTrailingGap } ?? 0
        return layout
    }

    /// How far the bar reaches from the body's left edge, so modules can start their header after it.
    static func width(for model: NotchViewModel) -> CGFloat {
        leadingInset + fit(for: model).contentWidth + trailingGap
    }

    /// Fits the bar beside the camera cutout. Tabs never shrink below `minButtonWidth`: favorites past the
    /// room drop off from the lowest ranked, and adding a favorite is refused once the bar is full, so that
    /// only happens to favorites saved before (or a smaller screen). Those, and every module without a tab,
    /// live in the Library.
    struct Fit {
        let available: CGFloat
        let buttonWidth: CGFloat
        /// The "Home" navigation choice: the current module's name instead of Home and the tabs.
        let usesNameButton: Bool
        let contentWidth: CGFloat
        /// The tab modules shown, in order.
        let tabModuleIDs: [String]
        /// How many tabs the bar has room for beside its place buttons.
        let capacity: Int
    }

    static func fit(for model: NotchViewModel) -> Fit {
        let layout = model.layout
        let sideWidth = (layout.bodySize(for: .expanded).width - layout.bandCenterWidth) / 2
        let minButtonWidth = layout.isPreview ? 20 : Self.minButtonWidth
        let available = max(0, sideWidth - leadingInset - trailingGap)
        if model.arrangement.navigation == .menu {
            let width = menuButtonWidth(title: menuTitle(for: model)) + spacing + buttonSize.width
            return Fit(available: available, buttonWidth: buttonSize.width, usesNameButton: true,
                       contentWidth: min(width, available), tabModuleIDs: [], capacity: 0)
        }
        let places = model.homeIsAvailable ? 2 : 1
        var capacity = 0
        while barWidth(places: places, tabs: capacity + 1, buttonWidth: minButtonWidth) <= available { capacity += 1 }
        let tabs = Array(model.tabModules.map(\.moduleID).prefix(capacity))
        let buttons = CGFloat(places + tabs.count)
        let gaps = barWidth(places: places, tabs: tabs.count, buttonWidth: 0)
        let buttonWidth = min(buttonSize.width, max(minButtonWidth, floor((available - gaps) / buttons)))
        let width = barWidth(places: places, tabs: tabs.count, buttonWidth: buttonWidth)
        return Fit(available: available, buttonWidth: buttonWidth, usesNameButton: false,
                   contentWidth: min(width, available), tabModuleIDs: tabs, capacity: capacity)
    }

    /// Place buttons side by side, then the divider and the tabs.
    private static func barWidth(places: Int, tabs: Int, buttonWidth: CGFloat) -> CGFloat {
        let placesWidth = CGFloat(places) * buttonWidth + CGFloat(max(0, places - 1)) * spacing
        guard tabs > 0 else { return placesWidth }
        return placesWidth + dividerWidth + CGFloat(tabs) * buttonWidth + CGFloat(tabs - 1) * spacing
    }

    /// Icon, name and chevron of the "Home" choice's name button.
    private static func menuButtonWidth(title: String) -> CGFloat {
        let text = (title as NSString).size(withAttributes: [.font: titleFont]).width
        return 8 + 14 + 6 + ceil(text) + 2 + 6 + 10 + 8
    }

    static func menuTitle(for model: NotchViewModel) -> String {
        if model.showsHome { return String(localized: "Home", comment: "The notch's Home, its title in the bar") }
        if model.showsLibrary { return String(localized: "Library") }
        return model.selectedModule?.title ?? ""
    }

    /// The name button's icon: where the person is.
    static func menuSymbol(for model: NotchViewModel) -> String {
        if model.showsHome { return HomeSymbol.name }
        if model.showsLibrary { return LibrarySymbol.name }
        return model.selectedModule?.symbol ?? "square"
    }

    var body: some View {
        let fit = Self.fit(for: model)
        let libraryFirst = model.arrangement.librarySide == .left
        HStack(spacing: Self.spacing) {
            if fit.usesNameButton {
                if libraryFirst { libraryButton(fit) }
                menuNameButton
                if !libraryFirst { libraryButton(fit) }
            } else if model.homeIsAvailable {
                if libraryFirst { libraryButton(fit) }
                homeButton(fit)
                if !libraryFirst { libraryButton(fit) }
                if !fit.tabModuleIDs.isEmpty { divider }
                tabs(fit)
            } else if libraryFirst {
                libraryButton(fit)
                if !fit.tabModuleIDs.isEmpty { divider }
                tabs(fit)
            } else {
                tabs(fit)
                if !fit.tabModuleIDs.isEmpty { divider }
                libraryButton(fit)
            }
        }
        .frame(width: fit.contentWidth, alignment: .leading)
        .clipped()
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85), value: model.currentPlace)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85), value: fit.tabModuleIDs)
        // Outside the clip, so the tip can hang below the bar over the page.
        .overlayPreferenceValue(BarTipAnchors.self, alignment: .topLeading) { anchors in
            GeometryReader { proxy in
                if let id = shownTip ?? model.snapshotBarTip, let anchor = anchors[id], let text = tipText(id) {
                    let rect = proxy[anchor]
                    // Centred under the button, but never closer than 8 pt to the notch's left edge.
                    let left = 8 - Self.leadingInset
                    NotchTip(text: text)
                        .frame(minWidth: 2 * max(0, rect.midX - left))
                        // Its own width, even when wider than the bar.
                        .fixedSize()
                        .offset(x: left, y: rect.maxY + Self.tipGap)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -3)))
                }
            }
            .allowsHitTesting(false)
        }
        .onChange(of: model.currentPlace) { hideTip() }
        .onChange(of: model.isShowingMenu) { if model.isShowingMenu { hideTip() } }
        .onDisappear { tipTask?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Modules"))
    }

    /// A tip appears once the pointer rests on a button, then follows it from button to button straight away.
    private func tipHover(_ id: String, _ inside: Bool) {
        if inside {
            hoveredTip = id
            tipTask?.cancel()
            guard shownTip == nil else {
                withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85)) { shownTip = id }
                return
            }
            tipTask = Task {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, hoveredTip == id else { return }
                withAnimation(.easeOut(duration: 0.15)) { shownTip = id }
            }
        } else if hoveredTip == id {
            hoveredTip = nil
            tipTask?.cancel()
            // A moment's grace, so crossing the gap to the next button doesn't blink the tip.
            tipTask = Task {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.15)) { shownTip = nil }
            }
        }
    }

    /// A click or key moved somewhere: the tip has done its job until the pointer comes back.
    private func hideTip() {
        tipTask?.cancel()
        hoveredTip = nil
        withAnimation(.easeOut(duration: 0.15)) { shownTip = nil }
    }

    /// "Shelf — press 1": the button's name and the key that does the same. The Library has no key.
    private func tipText(_ id: String) -> Text? {
        if id == Self.libraryTip {
            return Text(model.homeIsAvailable ? librarySwipeHelp : String(localized: "Library"))
        }
        if id == Self.homeTip {
            // The "Home" choice's name button closes Home while it shows, and 0 does nothing there.
            return model.arrangement.navigation == .menu && model.showsHome ? nil : Self.keyTip(String(localized: "Home"), key: 0)
        }
        guard let module = model.modules.first(where: { $0.moduleID == id }) else { return nil }
        return Self.keyTip(module.title, key: model.numberKey(for: id))
    }

    private static func keyTip(_ title: String, key: Int?) -> Text {
        guard let key else { return Text(title) }
        let digit = Text(verbatim: "\(key)").fontWeight(.bold).foregroundStyle(.white)
        return Text("\(title) — press \(digit)", comment: "Tooltip of a notch tab: its name and the number key that shows it")
    }

    /// VoiceOver hears the key after what the button does.
    private static func keyHint(_ hint: String, key: Int?) -> Text {
        guard let key else { return Text(hint) }
        return Text("\(hint) Press \(key).", comment: "VoiceOver hint of a notch tab, then its number key")
    }

    private var divider: some View {
        Capsule()
            .fill(.white.opacity(0.16))
            .frame(width: 1, height: 12)
            .frame(width: Self.dividerWidth - Self.spacing * 2)
            .accessibilityHidden(true)
    }

    private func tabs(_ fit: Fit) -> some View {
        ForEach(fit.tabModuleIDs, id: \.self) { id in
            if let module = model.modules.first(where: { $0.moduleID == id }) {
                let isSelected = model.showsModule && id == model.selectedModule?.moduleID
                NotchBarButton(symbol: module.symbol, isSelected: isSelected, highlight: highlight,
                               width: fit.buttonWidth) {
                    hideTip(); model.select(id)
                }
                .moduleMenu(model: model, moduleID: id)
                .barTip(id, onHover: tipHover)
                .accessibilityLabel(Text(module.title))
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityHint(Self.keyHint(String(localized: "Shows \(module.title) in the notch."),
                                                key: model.numberKey(for: id)))
                .moduleMenuAccessibilityActions(model: model, moduleID: id)
                .transition(.opacity)
            }
        }
    }

    private func homeButton(_ fit: Fit) -> some View {
        NotchBarButton(symbol: HomeSymbol.name, isSelected: model.showsHome, highlight: highlight,
                       width: fit.buttonWidth) {
            hideTip(); model.toggleHome()
        }
        .barTip(Self.homeTip, onHover: tipHover)
        .accessibilityLabel(Text("Home"))
        .accessibilityAddTraits(model.showsHome ? [.isSelected] : [])
        .accessibilityHint(Self.keyHint(String(localized: "Shows your widgets."), key: 0))
    }

    private var librarySwipeHelp: String {
        model.arrangement.librarySide == .left
            ? String(localized: "Library (or swipe right on Home)", comment: "Library button's tooltip: fingers move right")
            : String(localized: "Library (or swipe left on Home)", comment: "Library button's tooltip: fingers move left")
    }

    private func libraryButton(_ fit: Fit) -> some View {
        NotchBarButton(symbol: LibrarySymbol.name, isSelected: model.showsLibrary, highlight: highlight,
                              width: fit.buttonWidth) {
            hideTip(); model.toggleLibrary()
        }
        .barTip(Self.libraryTip, onHover: tipHover)
        .accessibilityLabel(Text("Library"))
        .accessibilityAddTraits(model.showsLibrary ? [.isSelected] : [])
        .accessibilityHint(Text("Shows every module, with a search."))
    }

    /// "Home" navigation: the current module's (or the Library's) icon and name; click for Home.
    private var menuNameButton: some View {
        Button {
            hideTip(); model.toggleHome()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: Self.menuSymbol(for: model))
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14)
                Text(Self.menuTitle(for: model))
                    .font(Font(Self.titleFont))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
                    .rotationEffect(.degrees(model.showsHome ? 180 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: Self.buttonSize.height)
            .background(.white.opacity(model.showsHome ? 0.16 : isMenuHovered ? 0.13 : 0.08), in: Capsule())
            .foregroundStyle(.white)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isMenuHovered = $0 }
        // On Home with no module to go back to, there is nowhere else to go.
        .disabled(model.showsHome && model.selectedModule == nil)
        .accessibilityLabel(Text(model.showsHome ? String(localized: "Close Home") : String(localized: "\(Self.menuTitle(for: model)), opens Home")))
        .barTip(Self.homeTip, onHover: tipHover)
        .accessibilityHint(Self.keyHint(String(localized: "Shows your widgets."), key: model.showsHome ? nil : 0))
    }
}

/// Where each bar button sits, so its tip can hang under it.
private struct BarTipAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    func barTip(_ id: String, onHover: @escaping (String, Bool) -> Void) -> some View {
        anchorPreference(key: BarTipAnchors.self, value: .bounds) { [id: $0] }
            .onHover { onHover(id, $0) }
    }
}

/// A tooltip drawn in the notch, for a bar button or a chart segment: a small grey capsule.
public struct NotchTip: View {
    let text: Text
    let hasShadow: Bool

    /// - Parameter hasShadow: off near the notch's bottom edge, where it would darken the notch's own shadow.
    public init(text: Text, hasShadow: Bool = true) {
        self.text = text
        self.hasShadow = hasShadow
    }

    public var body: some View {
        text
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.75))
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.opacity)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Color(white: 0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(hasShadow ? 0.5 : 0), radius: 8, y: 3)
            .allowsHitTesting(false)
            // VoiceOver reads the same words from the control's own label.
            .accessibilityHidden(true)
    }
}

/// The Library's symbol, in the bar and the Notch settings.
public enum LibrarySymbol {
    public static let name = "square.grid.2x2"
}

/// One icon button in the bar (and the tab beside the camera). The selected one sits on a soft capsule that
/// slides between buttons (with Reduce Motion it fades from one to the next instead).
struct NotchBarButton: View {
    let symbol: String
    let isSelected: Bool
    let highlight: Namespace.ID
    let width: CGFloat
    /// The selection capsule glides here from the button before (off for the tab beside the camera, which
    /// would carry it across under the camera).
    var glides = true
    /// A name after the icon (the tab beside the camera); the button then takes its width from `width`.
    var title: String?
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: title == nil ? nil : 14)
                if let title {
                    Text(title)
                        .font(Font(NotchModuleBar.titleFont))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
                .padding(.horizontal, title == nil ? 0 : 8)
                .foregroundStyle(.white.opacity(isSelected ? 1 : isHovered ? 0.85 : 0.5))
                .frame(width: width, height: NotchModuleBar.buttonSize.height)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(.white.opacity(0.16))
                            .modifier(SelectionSlide(namespace: highlight, slides: glides && !reduceMotion))
                            .transition(.opacity)
                    } else if isHovered {
                        Capsule().fill(.white.opacity(0.07))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// The selection capsule glides between bar buttons, unless Reduce Motion is on.
private struct SelectionSlide: ViewModifier {
    let namespace: Namespace.ID
    let slides: Bool

    func body(content: Content) -> some View {
        if slides {
            content.matchedGeometryEffect(id: "selection", in: namespace)
        } else {
            content
        }
    }
}
