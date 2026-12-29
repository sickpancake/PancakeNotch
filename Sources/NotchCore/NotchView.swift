import SwiftUI

/// Root view of the notch window: the black notch outline, anchored to the top center,
/// morphing between states and revealing its content.
struct NotchView: View {
    let model: NotchViewModel
    var snapshotTheme: NotchTheme?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    /// The bar's selection capsule glides between its buttons.
    @Namespace private var barHighlight

    var body: some View {
        let state = model.state
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                if reduceMotion {
                    // Reduce Motion: cross-fade between states instead of morphing the outline. A peek
                    // strip coming or going under the ears cross-fades too, rather than the outline growing.
                    notch(state: state)
                        .id(OutlineID(state: state, isPeeking: state == .compact && model.layout.isPeeking,
                                      showsMissedPeekStrip: state == .expanded && model.layout.showsMissedPeekStrip))
                        .transition(.opacity)
                } else {
                    notch(state: state)
                }
            }
            .onHover { model.hoverChanged($0) }
            .onTapGesture { model.tap() }
            .accessibilityElement(children: state == .expanded ? .contain : .ignore)
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityAddTraits(state == .expanded ? [] : .isButton)
            .accessibilityAction { model.open() }
            .accessibilityAction(named: Text("Close")) { model.close() }

            if state == .compact, !model.layout.isPeeking, model.isShowingOverflowPopover,
               let overflow = model.earOverflow {
                let hidden = model.overflowModules
                if !hidden.isEmpty {
                    EarOverflowPopoverView(
                        modules: hidden,
                        showsHomeHint: model.homeIsAvailable,
                        reduceMotion: reduceMotion,
                        onSelect: { model.openFromOverflowPopover($0) },
                        onHover: { model.earOverflowPopoverHoverChanged($0) }
                    )
                    .padding(.top, model.layout.geometry.compactHeight)
                    .offset(x: overflowPopoverOffsetX(side: overflow.side, layout: model.layout))
                    .transition(reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)).combined(with: .offset(y: -3)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The window sits over the notch, which AppKit reports as unsafe area; draw into it anyway.
        .ignoresSafeArea()
    }

    /// Horizontal offset from the notch center for the overflow popover, anchored under the "+n" chip
    /// and clamped inside the panel's horizontal room on narrow screens.
    private func overflowPopoverOffsetX(side: NotchViewModel.EarOverflow.Side, layout: NotchLayout) -> CGFloat {
        let chipCenter = layout.bodySize(for: .compact).width / 2 - NotchLayout.earCountWidth / 2
        let maxCenter = max(0, layout.bodySize(for: .expanded).width / 2 - EarOverflowPopoverView.width / 2)
        let clamped = min(chipCenter, maxCenter)
        return side == .left ? -clamped : clamped
    }

    private var accessibilityLabel: String {
        guard model.state != .expanded else { return "PancakeNotch" }
        var statuses = model.rankedModules.compactMap(\.accessibilityStatus)
        if let overflow = model.earOverflow, model.state == .compact {
            let names = model.overflowModules.map(\.title).joined(separator: ", ")
            if names.isEmpty {
                statuses.append(overflow.count == 1
                    ? String(localized: "1 more active module", comment: "Ear overflow chip")
                    : String(localized: "\(overflow.count) more active modules", comment: "Ear overflow chip"))
            } else {
                statuses.append(overflow.count == 1
                    ? String(localized: "1 more module: \(names)", comment: "Ear overflow chip")
                    : String(localized: "\(overflow.count) more modules: \(names)", comment: "Ear overflow chip"))
            }
        }
        return (["PancakeNotch"] + statuses).joined(separator: ", ")
    }

    private func notch(state: NotchState) -> some View {
        let layout = model.layout
        let shape = NotchShape(layout.radii(for: state))
        let size = layout.shapeSize(for: state)
        let ears = model.ears(layout: layout)
        let theme = snapshotTheme ?? ThemeSettings.shared.theme.resolved(
            reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
        )
        let glassShade = ThemeSettings.shared.glassShade
        // Only the open notch is themed; closed and compact stay pure black like the camera cutout.
        let isThemed = state == .expanded && theme != .monochrome
        let isFrosted = isThemed && theme == .frosted
        return ZStack(alignment: .top) {
            if isThemed {
                ThemeBackdrop(theme: theme, cutout: layout.geometry.notchRect.size,
                              isSnapshot: model.snapshotClock != nil, shadesPage: !model.showsHome || layout.showsMissedPeekStrip,
                              glassShade: glassShade, radii: layout.radii(for: state))
                    .id(theme)
                    // In before the black above has faded away, out after it's back: with both half faded,
                    // sharp text behind the notch would flash through.
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.08)),
                                            removal: .opacity.animation(.easeIn(duration: 0.1).delay(0.2))))
            }
            // Fades away over the backdrop as the notch opens, and back before it closes.
            Color.black.opacity(isThemed ? 0 : 1)
            content(layout: layout, state: state)
                .environment(\.surfaceTheme, isThemed ? theme : .monochrome)
                .environment(\.glassShade, glassShade)
            if ears.left != nil || ears.right != nil {
                CompactEarsView(left: ears.left, right: ears.right,
                                overflow: model.earOverflow,
                                isAsleep: model.earsAsleep,
                                layout: layout, state: state, reduceMotion: reduceMotion)
            }
            if state == .compact, !layout.isPeeking, let overflow = model.earOverflow {
                // Tracks pointer entry/exit on the "+n" count even when sliding from the adjacent ear.
                Color.clear
                    .frame(width: NotchLayout.earCountWidth, height: layout.geometry.compactHeight)
                    .contentShape(Rectangle())
                    .onHover { model.earOverflowChipHoverChanged($0) }
                    .frame(width: layout.bodySize(for: .compact).width, height: layout.geometry.compactHeight,
                           alignment: overflow.side == .left ? .leading : .trailing)
            }
            if state == .compact, let peek = model.peekView {
                peek
                    .frame(width: layout.bodySize(for: .compact).width, height: NotchLayout.peekStripHeight)
                    .frame(width: size.width)
                    .onHover { _ in model.updatePeekHover() }
                    .padding(.top, layout.geometry.compactHeight)
                    .transition(.opacity)
            }
            if state == .expanded, layout.showsMissedPeekStrip, model.isOnScreen {
                let records = model.peekHistoryForStrip
                MissedPeekStrip(model: model, records: records, width: layout.bodySize(for: .expanded).width)
                    .id(records.first?.id)
                    .frame(width: layout.bodySize(for: .expanded).width, height: NotchLayout.peekStripHeight)
                    .frame(width: size.width, height: size.height, alignment: .bottom)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(state == .expanded && !isThemed ? 0.5 : 0), radius: 14, y: 6)
        // Kept while closed and only faded, so they resize with the panel: added on opening, they would
        // hang around it at full size.
        .background { if theme != .monochrome { OutlineShadow(shape: shape).opacity(isThemed ? 1 : 0) } }
        // A thin light edge, stronger toward the bottom, so frost stands out from a dark desktop.
        .overlay {
            if theme == .frosted {
                shape.stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.16)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .opacity(isFrosted ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Content is laid out at its final size and revealed by the morphing outline,
    /// so nothing reflows mid-animation.
    @ViewBuilder
    private func content(layout: NotchLayout, state: NotchState) -> some View {
        switch state {
        case .compact:
            // A module's ears are drawn by `CompactEarsView` in every state.
            if model.modules.isEmpty, model.isPinned {
                CompactPlaceholderView(layout: layout)
                    .frame(width: layout.bodySize(for: .compact).width, height: layout.bodySize(for: .compact).height)
                    .transition(.opacity)
            }
        case .closed:
            EmptyView()
        case .expanded:
            let barWidth = model.showsModuleBar ? NotchModuleBar.width(for: model) : 0
            let visiting = model.visitingModule
            let tab = visiting.map { NotchModuleBar.VisitingTab(title: $0.title, layout: layout) }
            let notch = layout.geometry.notchRect
            ZStack(alignment: .topLeading) {
                Group {
                    if !model.showsModule {
                        NotchHubPager(model: model, layout: layout)
                            .transition(reduceMotion ? .opacity : .entrance(model.entrance))
                    } else if let module = model.selectedModule {
                        module.expandedView(layout: NotchModuleBar.moduleLayout(layout, tab: tab))
                            .id(module.moduleID)
                            .transition(reduceMotion ? .opacity : .entrance(model.entrance))
                    } else {
                        ExpandedPlaceholderView(layout: layout)
                    }
                }
                .environment(\.notchModuleBarWidth, barWidth)
                .environment(\.notchVisitingTabWidth, tab?.reserved ?? 0)
                if model.showsModuleBar {
                    NotchModuleBar(model: model, highlight: barHighlight)
                        .frame(height: notch.height)
                        .padding(.leading, NotchModuleBar.leadingInset)
                        .transition(.opacity)
                }
                if let visiting, let tab {
                    NotchVisitingTab(model: model, module: visiting, highlight: barHighlight, width: tab.width)
                        .frame(height: notch.height)
                        .padding(.leading, tab.leading)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .frame(width: layout.bodySize(for: .expanded).width, height: layout.bodySize(for: .expanded).height, alignment: .topLeading)
            .transition(reduceMotion ? .opacity : .blurReveal)
        }
    }
}

/// The missed strips in a quiet foot under the open panel. They keep the compact strip's one-line type and
/// take turns every few seconds, so the grid and module pages keep their regular layout.
private struct MissedPeekStrip: View {
    private static let period: TimeInterval = 4

    let model: NotchViewModel
    let records: [PeekRecord]
    let width: CGFloat
    @State private var startedAt = Date()
    @State private var extraTurns = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A fixed lane keeps the centered label from sliding sideways as entries change length.
        let lineWidth = max(120, width - 220)
        HStack(spacing: 6) {
            Text("While you were away")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize()
                .accessibilityHidden(true)
            Text("·")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
                .accessibilityHidden(true)
            TimelineView(.periodic(from: startedAt, by: Self.period)) { timeline in
                if !records.isEmpty {
                    let automatic = Int(max(0, timeline.date.timeIntervalSince(startedAt)) / Self.period)
                    let index = (automatic + extraTurns) % records.count
                    let record = records[index]
                    if let module = model.modules.first(where: { $0.moduleID == record.moduleID }) {
                        MissedPeekLine(record: record, module: module, width: lineWidth, now: model.snapshotClock ?? timeline.date,
                                       reduceMotion: reduceMotion, position: index + 1, count: records.count,
                                       advance: { extraTurns += 1 }) {
                            model.openMissedPeek(record)
                        }
                        .disabled(model.isModuleHeld)
                        .onChange(of: record.id, initial: true) {
                            // A fading strip can still tick during a quick reopen.
                            if records.first?.id == model.peekHistory.first?.id { model.missedPeekShown(record) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One line of the foot; clicking it opens the module that would have shown the strip.
private struct MissedPeekLine: View {
    let record: PeekRecord
    let module: any NotchModule
    let width: CGFloat
    let now: Date
    let reduceMotion: Bool
    let position: Int
    let count: Int
    let advance: () -> Void
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        let ago = record.timeAgo(now: now)
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: module.symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(isHovered ? 0.75 : 0.6))
                    .contentTransition(.opacity)
                Text(record.text)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(isHovered ? 0.9 : 0.75))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                Text(ago)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(isHovered ? 0.65 : 0.55))
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.opacity)
            }
            .frame(width: width, alignment: .leading)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.25), value: record.id)
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityLabel(Text("While you were away, \(module.title), \(record.text), \(ago)"))
        .accessibilityValue(Text("\(position) of \(count)", comment: "Missed peek: its place in the rotating list"))
        .accessibilityHint(Text("Opens \(module.title)"))
        .accessibilityAction(named: Text("Next missed peek")) { advance() }
        .help(Text(record.text))
    }
}

/// Home and the Library side by side, sliding as one: between them a swipe moves the pages with the fingers,
/// and the buttons glide them (ADR-0045). At rest only the current one is drawn.
private struct NotchHubPager: View {
    let model: NotchViewModel
    let layout: NotchLayout

    var body: some View {
        let pages = model.hubPages
        let width = layout.bodySize(for: .expanded).width
        let current = model.hubPlace
        let position = model.hubPosition ?? CGFloat(pages.firstIndex(of: current) ?? 0)
        let shown = model.hubPosition == nil ? [current] : pages
        // A page that comes in starts beside the one the move started from.
        let origin = CGFloat(model.hubOrigin ?? Int(position.rounded()))
        ZStack(alignment: .topLeading) {
            ForEach(shown, id: \.self) { place in
                let index = CGFloat(pages.firstIndex(of: place) ?? 0)
                page(place)
                    .offset(x: (index - position) * width)
                    .transition(.asymmetric(insertion: .offset(x: (position - origin) * width), removal: .identity))
                    // Only the page in front takes clicks and VoiceOver.
                    .allowsHitTesting(place == current)
                    .accessibilityHidden(place != current)
            }
        }
        .frame(width: width, height: layout.bodySize(for: .expanded).height, alignment: .topLeading)
        // The bar owns the top row left of the camera; a page sliding past (its Edit and gear buttons) shows
        // only right of it, so it passes under the camera instead of over the bar's buttons.
        .mask(alignment: .topLeading) {
            let notch = layout.geometry.notchRect.size
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: (width + notch.width) / 2)
                    Rectangle()
                }
                .frame(height: notch.height)
                Rectangle()
            }
        }
    }

    @ViewBuilder
    private func page(_ place: NotchPlace) -> some View {
        switch place {
        case .library: NotchLibraryView(model: model, layout: layout)
        default: NotchHomeView(model: model, layout: layout)
        }
    }
}

/// The module showing has no tab in the bar: its icon sits just right of the camera, lit like a selected
/// tab (ADR-0045). A click or right-click shows its menu, where it can be made a favorite.
private struct NotchVisitingTab: View {
    let model: NotchViewModel
    let module: any NotchModule
    let highlight: Namespace.ID
    let width: CGFloat
    /// Lets the button's press (VoiceOver's, as clicks go straight to the menu) show the menu too.
    @State private var menuAnchor = ModuleMenuAnchor()

    var body: some View {
        NotchBarButton(symbol: module.symbol, isSelected: true, highlight: highlight, width: width, glides: false,
                       title: module.title) {
            menuAnchor.showMenu()
        }
            .moduleMenu(model: model, moduleID: module.moduleID, onClick: true, anchor: menuAnchor)
            .help(Text(help))
            .accessibilityLabel(Text(module.title))
            .accessibilityAddTraits(.isSelected)
            .accessibilityHint(Text("Showing now. It has no tab in the bar."))
            .moduleMenuAccessibilityActions(model: model, moduleID: module.moduleID)
    }

    private var help: String {
        guard model.editsFavorites else { return module.title }
        return model.canAddFavorite
            ? String(localized: "\(module.title) · Click to add it to Favorites", comment: "Tooltip of the icon beside the camera")
            : String(localized: "\(module.title) · \(LibraryText.noRoom)", comment: "Tooltip of the icon beside the camera with a full bar")
    }
}

/// What the Reduce Motion cross-fade swaps on: the state, and whether Compact shows a peek strip or the
/// open notch its missed-peeks foot.
private struct OutlineID: Hashable {
    let state: NotchState
    let isPeeking: Bool
    let showsMissedPeekStrip: Bool
}

/// Expanded panel shown while every module is switched off.
private struct ExpandedPlaceholderView: View {
    let layout: NotchLayout

    var body: some View {
        let notch = layout.geometry.notchRect.size
        VStack(spacing: 0) {
            // Top band beside the hardware notch; nothing may sit under the cutout itself.
            HStack(spacing: 0) {
                Text("PancakeNotch")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: notch.width)
                Color.clear.frame(maxWidth: .infinity)
            }
            .frame(height: notch.height)
            .padding(.horizontal, 20)

            VStack(spacing: 8) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white.opacity(0.4))
                    .accessibilityHidden(true)
                Text("No modules on")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Turn on Now Playing or the Shelf on the Modules page.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 12)
        }
    }
}

/// Sample compact ears, shown only via `PANCAKENOTCH_DEBUG_STATE=compact` while no module is on.
private struct CompactPlaceholderView: View {
    let layout: NotchLayout

    var body: some View {
        let ear = layout.compactEarWidth
        let height = layout.bodySize(for: .compact).height
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.white.opacity(0.18))
                .overlay(Image(systemName: "music.note").font(.system(size: 10)).foregroundStyle(.white.opacity(0.7)))
                .frame(width: height - 12, height: height - 12)
                .frame(width: ear)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach([0.45, 0.8, 0.6, 0.35], id: \.self) { level in
                    Capsule().fill(.white.opacity(0.7)).frame(width: 2.5, height: (height - 16) * level)
                }
            }
            .frame(width: ear)
        }
        .accessibilityHidden(true)
    }
}

private extension AnyTransition {
    /// Content fades in from a soft blur while growing down from the notch.
    static var blurReveal: AnyTransition {
        .modifier(
            active: BlurRevealModifier(progress: 0),
            identity: BlurRevealModifier(progress: 1)
        )
    }

    /// A page arriving in the open notch comes from where the person looked: from its side of the bar for a
    /// swipe, an arrow key or a tab; grown a little from the bar's corner for Home or the Library from their
    /// buttons; grown out of the tile clicked in the Library. The page leaving always blurs away where it is,
    /// so a change of direction never slides it the wrong way.
    static func entrance(_ entrance: NotchEntrance) -> AnyTransition {
        let insertion: AnyTransition = switch entrance {
        case .slide(let forward):
            .modifier(active: SlideBlurModifier(offset: forward ? 34 : -34, blur: 6, opacity: 0, scale: 1),
                      identity: SlideBlurModifier(offset: 0, blur: 0, opacity: 1, scale: 1))
        case .reveal:
            .modifier(active: SlideBlurModifier(offset: 0, blur: 5, opacity: 0, scale: 0.96),
                      identity: SlideBlurModifier(offset: 0, blur: 0, opacity: 1, scale: 1))
        case .grow(let anchor):
            .modifier(active: SlideBlurModifier(offset: 0, blur: 4, opacity: 0, scale: 0.4, anchor: anchor),
                      identity: SlideBlurModifier(offset: 0, blur: 0, opacity: 1, scale: 1, anchor: anchor))
        }
        return .asymmetric(
            insertion: insertion,
            removal: .modifier(
                active: SlideBlurModifier(offset: 0, blur: 6, opacity: 0, scale: 0.97),
                identity: SlideBlurModifier(offset: 0, blur: 0, opacity: 1, scale: 1)
            )
        )
    }
}

private struct SlideBlurModifier: ViewModifier {
    let offset: CGFloat
    let blur: CGFloat
    let opacity: Double
    let scale: CGFloat
    var anchor: UnitPoint = .topLeading

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .scaleEffect(scale, anchor: anchor)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

/// The ears' content, kept in every state so it can move: it slides out from under the notch as the ears
/// grow, and back under it as they shrink, where the hardware cutout hides it. That reads even on a black
/// app, where the black ears themselves can't be seen. Hidden (and not clickable) unless Compact. When an
/// ear changes hands (another module becomes active), the old content shrinks away and the new one grows in.
private struct CompactEarsView: View {
    let left: NotchViewModel.EarSlot?
    let right: NotchViewModel.EarSlot?
    /// Active modules that didn't fit: counted ("+2") at the outer edge of the ear on `overflow.side`.
    let overflow: NotchViewModel.EarOverflow?
    /// Settled in Closed: the frames stay (so waking slides the ears out as before) but hold nothing,
    /// and waking isn't a change of ears to animate.
    let isAsleep: Bool
    let layout: NotchLayout
    let state: NotchState
    let reduceMotion: Bool

    var body: some View {
        let width = layout.compactEarWidth
        // The ears are as tall as the menu bar even while a peek strip hangs below them.
        let height = layout.geometry.compactHeight
        let isShown = state == .compact
        // Closed: tucked in toward the middle, under the notch. Reduce Motion only fades.
        let tuck = state == .closed && !reduceMotion ? width + 8 : 0
        HStack(spacing: 0) {
            ear(left, count: count(in: left, side: .left), outerEdge: .leading,
                width: width, height: height)
                .offset(x: tuck)
            Spacer(minLength: 0)
            ear(right, count: count(in: right, side: .right), outerEdge: .trailing,
                width: width, height: height)
                .offset(x: -tuck)
        }
        .frame(width: layout.bodySize(for: .compact).width, height: height)
        // Fading out to Closed waits until the content is under the notch, so the slide stays visible.
        .animation(fade(isShown: isShown)) { $0.opacity(isShown ? 1 : 0) }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.85), value: [left?.id, right?.id])
        // The count fades in or out and the ear's content makes room for it; a new number rolls.
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.25), value: overflow)
        .allowsHitTesting(false)
        .accessibilityHidden(!isShown)
    }

    /// The "+n" shown in an ear: the overflow count on its side, plus what the ear's module folded into it
    /// (the Timer's other timers). Only in an ear that shows a module, never alone in an empty one.
    private func count(in slot: NotchViewModel.EarSlot?, side: NotchViewModel.EarOverflow.Side) -> Int? {
        guard let slot, let overflow, overflow.side == side else { return nil }
        return overflow.count + slot.mergedCount
    }

    /// One ear: the module's content, and with `count` the "+n" overflow count at the ear's outer edge
    /// (inside the outline, never under the camera). The content keeps the rest of the ear: its module was
    /// laid out at `NotchLayout.compactEarContentWidth` for it.
    private func ear(_ slot: NotchViewModel.EarSlot?, count: Int?, outerEdge: HorizontalEdge,
                     width: CGFloat, height: CGFloat) -> some View {
        let shown = isAsleep ? nil : count
        let reserve = shown == nil ? 0 : NotchLayout.earCountWidth
        let contentAlignment: Alignment = shown == nil ? .center : (outerEdge == .leading ? .leading : .trailing)
        return HStack(spacing: 0) {
            if outerEdge == .leading { countView(shown, height: height) }
            ZStack {
                if let slot, !isAsleep {
                    slot.view
                        .id(slot.id)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .frame(width: width - reserve, height: height, alignment: contentAlignment)
            if outerEdge == .trailing { countView(shown, height: height) }
        }
        .frame(width: width, height: height, alignment: outerEdge == .leading ? .trailing : .leading)
    }

    /// The quiet "+n" sits in the middle of its slot, clear of the module content and the rounded edge.
    @ViewBuilder
    private func countView(_ count: Int?, height: CGFloat) -> some View {
        if let count {
            Text(verbatim: "+\(count)")
                .font(.system(size: 7.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(count)))
                .padding(.horizontal, 1)
                .frame(width: NotchLayout.earCountWidth, height: height)
                .offset(y: 1)
                .transition(.opacity)
        }
    }

    private func fade(isShown: Bool) -> Animation {
        if isShown { return .easeOut(duration: 0.18) }
        return state == .closed && !reduceMotion ? .easeIn(duration: 0.12).delay(0.3) : .easeOut(duration: 0.12)
    }
}

private struct BlurRevealModifier: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .blur(radius: (1 - progress) * 10)
            .scaleEffect(x: 1, y: 0.6 + 0.4 * progress, anchor: .top)
            .opacity(progress)
    }
}

/// Compact popover listing active modules that didn't fit beside the notch, in `EarAllocator` order.
/// Includes a 6 pt top hover bridge so moving straight down from "+n" into the menu never drops hover.
private struct EarOverflowPopoverView: View {
    static let width: CGFloat = 216
    private static let topGap: CGFloat = 6

    let modules: [any NotchModule]
    let showsHomeHint: Bool
    let reduceMotion: Bool
    let onSelect: (String) -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(modules, id: \.moduleID) { module in
                EarOverflowRow(module: module, action: { onSelect(module.moduleID) })
                    .transition(.opacity)
            }
            if showsHomeHint {
                Text("Click the count for Home", comment: "Ear overflow popover footer")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.top, 3)
                    .padding(.bottom, 2)
            }
        }
        .padding(6)
        .frame(width: Self.width, alignment: .leading)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 5)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.2), value: modules.map(\.moduleID))
        .padding(.top, Self.topGap)
        .contentShape(Rectangle())
        .onHover { onHover($0) }
    }
}

private struct EarOverflowRow: View {
    let module: any NotchModule
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(module.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if let status = module.menuStatus, !status.isEmpty {
                    Text(status)
                        .font(.system(size: 11, weight: .regular).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(.white.opacity(isHovered ? 0.12 : 0))
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityHint(Text("Opens \(module.title)", comment: "Ear overflow row hint"))
    }

    private var accessibilityLabel: String {
        if let status = module.menuStatus, !status.isEmpty {
            return "\(module.title), \(status)"
        }
        return module.title
    }
}
