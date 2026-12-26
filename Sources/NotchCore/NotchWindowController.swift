import AppKit
import os
import SwiftUI

/// Shows the notch window on its display and keeps it aligned with the hardware or virtual notch.
@MainActor
public final class NotchWindowController {
    private var panel: NotchPanel?
    private var container: NotchContainerView?
    public private(set) var model: NotchViewModel?
    private let initialState: NotchState?
    private let isMissionControlActive: @MainActor () -> Bool
    private var hasGeometry = false
    private var geometry: NotchGeometry?
    /// Set while the virtual notch was brought back by touching the screen's top edge.
    private var isHoverRevealed = false
    /// Whether the hover choice has the virtual notch hidden right now.
    private var virtualNotchHidden = false
    private var virtualRevealMonitors: [Any] = []

    /// - Parameters:
    ///   - initialState: if set, start in this state and pin it (debug/screenshot aid).
    ///   - arrangement: the user's module ranking and navigation settings.
    ///   - isMissionControlActive: whether Mission Control is up; injectable for tests.
    public init(
        initialState: NotchState? = nil,
        arrangement: ModuleArrangement = ModuleArrangement(),
        home: HomeSettings = HomeSettings(),
        isMissionControlActive: @escaping @MainActor () -> Bool = { MissionControlDetector.isActive }
    ) {
        self.initialState = initialState
        self.arrangement = arrangement
        self.home = home
        self.isMissionControlActive = isMissionControlActive
        // Drops on any notch (this one or a preview) and drags out of a module end unseen by the watcher.
        dragSettledObserver = NotificationCenter.default.addObserver(
            forName: NotchViewModel.dragSettled, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dragWatcher.dragSettled() }
        }
    }

    private static func same(_ lhs: [any NotchModule], _ rhs: [any NotchModule]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0 === $1 }
    }

    /// Hides the notch completely, e.g. while a full-screen app on the user's hide list is in front.
    public var isSuppressed = false {
        didSet {
            guard isSuppressed != oldValue else { return }
            updateVisibility()
        }
    }

    /// Hides the notch while a full-screen app fills the display (the user's setting, ADR-0030). Unlike
    /// `isSuppressed`, the keyboard shortcut still opens it; it hides again once it has closed.
    public var isHiddenForFullScreen = false {
        didSet {
            guard isHiddenForFullScreen != oldValue else { return }
            // Open right now (the user is in it): it hides once it has closed.
            isRevealed = isHiddenForFullScreen && (model?.state == .expanded || model?.layout.isPeeking == true)
            updateVisibility()
        }
    }

    /// Shown while hidden for full screen (opened by the shortcut, or open when hiding began), until the
    /// notch closes.
    private var isRevealed = false

    /// The user's on/off switch: off hides the notch until it's turned back on.
    public var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            updateVisibility()
        }
    }

    /// Called each time the notch opens (usage stats).
    public var onOpen: (() -> Void)? {
        didSet { model?.onOpen = onOpen }
    }

    /// Hover delays and haptics from Settings.
    public var behavior = NotchBehavior() {
        didSet { model?.behavior = behavior }
    }

    /// Whether the virtual notch stays visible or waits for a touch of the top edge (notchless screens).
    public var virtualVisibility: VirtualNotchVisibility = .visible {
        didSet {
            guard virtualVisibility != oldValue else { return }
            isHoverRevealed = false
            syncVirtualVisibility()
        }
    }

    /// The modules in the notch (any order: the arrangement ranks them). Empty shows the placeholder
    /// and refuses drops.
    public var modules: [any NotchModule] = [] {
        didSet {
            guard !Self.same(modules, oldValue) else { return }
            model?.modules = modules
            updateDragWatcher()
        }
    }

    /// Ranking, favorites, ear sides and navigation, shared with the app window.
    public let arrangement: ModuleArrangement

    /// Home's layout and options, shared with the app window's editor.
    public let home: HomeSettings

    /// Home's gear: opens the app window.
    public var openSettings: (() -> Void)? {
        didSet { model?.openSettings = openSettings }
    }

    /// Opens a page of the app window from Home (the editor, Modules, Statistics).
    public var openAppPage: ((NotchAppPage) -> Void)? {
        didSet { model?.openAppPage = openAppPage }
    }

    /// Draws Home's Battery and Statistics widgets.
    public var homeExtras: HomeExtraWidgets? {
        didSet { model?.homeExtras = homeExtras }
    }

    /// A module's view appeared in the open notch (statistics).
    public var onModuleShown: ((String) -> Void)? {
        didSet { model?.onModuleShown = onModuleShown }
    }

    /// When true, taking keyboard focus also activates the app (fallback if a non-activating
    /// panel doesn't receive keys while another app stays active).
    public var activatesForKeyFocus = false

    private var appToRestore: NSRunningApplication?
    private var scrollMonitor: Any?
    private let dragWatcher = NotchDragWatcher()
    private var dragSettledObserver: Any?
    /// Hands drags over the notch to the module.
    private let dropRouter = NotchDropRouter()
    private let logger = Logger(subsystem: "io.github.sickpancake.PancakeNotch", category: "notch")

    /// Opens or closes the notch (keyboard shortcut).
    public func toggle() {
        guard hasGeometry, !isSuppressed, isEnabled, let model else { return }
        let wasExpanded = model.state == .expanded
        if isHiddenForFullScreen, !isRevealed {
            isRevealed = true
            updateVisibility()
        }
        model.toggle()
        // Opened from the keyboard: keep using the keyboard inside it.
        if model.state == .expanded, !model.modules.isEmpty { takeKeyFocus() }
        // It couldn't open (e.g. Mission Control is up): hide again now. A close hides at its end.
        if !wasExpanded, model.state != .expanded { hideAfterReveal() }
    }

    /// Opens the notch on `moduleID`, switches to it if open on another page, or closes the notch
    /// if already showing `moduleID` (module keyboard shortcut).
    public func toggle(moduleID: String) {
        guard hasGeometry, !isSuppressed, isEnabled, let model,
              model.modules.contains(where: { $0.moduleID == moduleID }) else { return }
        let wasExpanded = model.state == .expanded
        if isHiddenForFullScreen, !isRevealed {
            isRevealed = true
            updateVisibility()
        }
        model.toggle(moduleID: moduleID)
        if model.state == .expanded, !model.modules.isEmpty { takeKeyFocus() }
        if !wasExpanded, model.state != .expanded { hideAfterReveal() }
    }

    /// Opens for a module's alert (ADR-0040) only where the user can see it: not while switched off,
    /// hidden for a listed app or without a display, and over a full-screen app only when the module asks
    /// (the Timer's setting). Opening the model behind a hidden window would leave it open, unseen, until
    /// the window came back. Mission Control refuses the open; then the reveal is undone at once.
    private func presentAttention(focusing moduleID: String, revealsInFullScreen: Bool) {
        guard hasGeometry, !isSuppressed, isEnabled, let model, model.state != .expanded else { return }
        if isHiddenForFullScreen, !isRevealed {
            guard revealsInFullScreen else { return }
            isRevealed = true
            updateVisibility()
        }
        model.openForAttention(focusing: moduleID)
        if model.state != .expanded { hideAfterReveal() }
    }

    /// Back to hidden once the notch the shortcut opened has finished closing (or shrinking: in full
    /// screen nothing stays around the notch).
    private func hideAfterReveal() {
        guard isRevealed, let model, model.state != .expanded, !model.layout.isPeeking else { return }
        isRevealed = false
        updateVisibility()
    }

    /// The notch can be on screen apart from the user's hover/auto-hide choice for a virtual one.
    var canShow: Bool {
        hasGeometry && !isSuppressed && isEnabled && (!isHiddenForFullScreen || isRevealed)
    }

    /// The window shows: there's a notch, the user wants it, no full-screen app hides it, and a
    /// hover-hidden virtual notch has been revealed.
    var isShowing: Bool {
        canShow && !virtualNotchHidden
    }

    /// Show, move, or hide the notch for new geometry. `nil` hides it (e.g. lid closed).
    public func update(geometry: NotchGeometry?) {
        self.geometry = geometry
        hasGeometry = geometry != nil
        guard let geometry else {
            isHoverRevealed = false
            syncVirtualVisibility()
            updateVisibility()
            return
        }
        var layout = NotchLayout(geometry: geometry)

        if let panel, let model {
            layout.panelHeight = model.layout.panelHeight
            layout.isPeeking = model.layout.isPeeking
            layout.showsMissedPeekStrip = model.layout.showsMissedPeekStrip
            model.layout = layout
            container?.contentSize = layout.largestWindowSize
            panel.showsOverflowPopover = model.isShowingOverflowPopover
            panel.fit(model.layout, state: model.state)
            model.updatePeekHover()
        } else {
            createPanel(layout: layout)
        }
        syncVirtualVisibility()
        updateVisibility()
    }

    private func updateVisibility() {
        model?.automaticPeeksAvailable = hasGeometry && !isSuppressed && isEnabled
        if isShowing {
            panel?.orderFrontRegardless()
        } else {
            // Hiding after a full-screen alert or a virtual notch peek is temporary.
            model?.reset(keepingPeekHistory: hasGeometry && isEnabled && !isSuppressed)
            panel?.orderOut(nil)
        }
        model?.isOnScreen = isShowing && panel?.occlusionState.contains(.visible) == true
        updateDragWatcher()
        updateVirtualRevealMonitor()
    }

    /// Recomputes whether the hover choice hides the virtual notch. State changes reach here through
    /// `fitWindow`; geometry and setting changes call it directly.
    private func syncVirtualVisibility(state: NotchState? = nil) {
        let effectiveState = state ?? model?.state
        if effectiveState != .closed { isHoverRevealed = false }
        let hidden = (virtualVisibility == .hover || geometry?.menuBarAutoHides == true)
            && geometry?.isSimulated == true
            && effectiveState == .closed
            && !isHoverRevealed
        guard hidden != virtualNotchHidden else {
            updateVirtualRevealMonitor()
            return
        }
        virtualNotchHidden = hidden
        updateVisibility()
    }

    /// The strip at the screen's very top that reveals a hidden virtual notch. It stays narrow and
    /// centered, so menu bar items below it remain clickable.
    static func virtualRevealTriggerFrame(geometry: NotchGeometry) -> CGRect {
        CGRect(
            x: geometry.notchRect.minX - 16,
            y: geometry.screenFrame.maxY - 2,
            width: geometry.notchRect.width + 32,
            height: 2
        )
    }

    /// Mouse moves are events, not polling; the monitor exists only while a virtual notch rests hidden
    /// and the notch itself can show.
    private func updateVirtualRevealMonitor() {
        let needed = hasGeometry
            && geometry?.isSimulated == true
            && (virtualVisibility == .hover || geometry?.menuBarAutoHides == true)
            && isEnabled
            && !isSuppressed
            && !isHiddenForFullScreen
        if needed, virtualRevealMonitors.isEmpty {
            let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.virtualRevealPointerMoved() }
            }) {
                virtualRevealMonitors.append(monitor)
            }
            if let monitor = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
                MainActor.assumeIsolated { self?.virtualRevealPointerMoved() }
                return event
            }) {
                virtualRevealMonitors.append(monitor)
            }
        } else if !needed {
            virtualRevealMonitors.forEach(NSEvent.removeMonitor)
            virtualRevealMonitors.removeAll()
        }
    }

    func virtualRevealPointerMoved(at point: CGPoint = NSEvent.mouseLocation) {
        guard let geometry, geometry.isSimulated, let model, model.state == .closed else { return }
        if NotchLayout.area(Self.virtualRevealTriggerFrame(geometry: geometry), contains: point) {
            guard !isHoverRevealed else { return }
            isHoverRevealed = true
            syncVirtualVisibility()
        } else if isHoverRevealed, !model.layout.outline(for: .closed, contains: point) {
            isHoverRevealed = false
            syncVirtualVisibility()
        }
    }

    /// Watches for file drags heading to the notch while it can show and a module takes drops. A virtual
    /// notch hidden only at rest still needs this watch: the approaching drag itself reveals and opens it.
    private func updateDragWatcher() {
        guard let model, !modules.isEmpty, !model.isPinned, canShow else {
            dragWatcher.stop()
            return
        }
        guard !dragWatcher.isRunning else { return }
        dragWatcher.zone = { [weak model] in
            guard let model else { return .zero }
            // The area the normal open panel covers, so the drop lands inside it.
            return NotchLayout(geometry: model.layout.geometry).outlineFrame(for: .expanded)
        }
        dragWatcher.accepts = { [weak model] pasteboard in
            model?.module(accepting: pasteboard) != nil
        }
        dragWatcher.floor = { [weak model] in model?.dragFloor(for: $0) }
        dragWatcher.onTrackingChange = { [weak panel, weak model] dragging in
            guard let panel, let model else { return }
            let guarded = dragging && model.modules.contains { $0.keepsDragsBelowMenuBar }
            panel.preparesForDrop = guarded
            panel.fit(model.layout, state: model.state)
        }
        dragWatcher.isOpen = { [weak model] in model?.state == .expanded }
        dragWatcher.onApproach = { [weak self, weak model] pasteboard in
            self?.logger.info("File drag approaching the notch: opening early")
            model?.dragApproached(pasteboard)
        }
        dragWatcher.onMove = { [weak self, weak model] pasteboard, location in
            guard let self, let model, model.state == .expanded, model.showsModule else { return }
            model.selectedModule?.dragApproaching(pasteboard, at: self.bodyPoint(screen: location, layout: model.layout))
        }
        dragWatcher.onLeave = { [weak model] in model?.dragExited() }
        dragWatcher.start()
    }

    /// Whether the early file-drag watch is installed (tests).
    var isDragWatcherRunning: Bool { dragWatcher.isRunning }

    private func createPanel(layout: NotchLayout) {
        let model = NotchViewModel(layout: layout, state: initialState ?? .closed, behavior: behavior, arrangement: arrangement,
                                   home: home, isMissionControlActive: isMissionControlActive)
        model.isPinned = initialState != nil
        model.onOpen = onOpen
        model.onModuleShown = onModuleShown
        model.openSettings = openSettings
        model.openAppPage = openAppPage
        model.homeExtras = homeExtras
        model.automaticPeeksAvailable = hasGeometry && !isSuppressed && isEnabled
        model.prepareAutomaticPeek = { [weak self] reveal in
            guard let self, self.hasGeometry, self.isEnabled, !self.isSuppressed else { return false }
            if self.isHiddenForFullScreen, !self.isRevealed {
                guard reveal else { return false }
                self.isRevealed = true
                self.updateVisibility()
            }
            return true
        }
        model.requestKeyFocus = { [weak self] in self?.takeKeyFocus() }
        model.presentAttention = { [weak self] moduleID, reveals in
            self?.presentAttention(focusing: moduleID, revealsInFullScreen: reveals)
        }
        model.releaseKeyFocus = { [weak self] in self?.releaseKeyFocus() }
        model.hasKeyFocus = { [weak self] in self?.panel?.isKeyWindow == true }
        let panel = NotchPanel(contentRect: NotchPanel.frame(for: model.layout, state: model.state))
        panel.onResignKey = { [weak self, weak model] in
            self?.appToRestore = nil
            model?.keyFocusLost()
        }
        let hostingView = NSHostingView(rootView: NotchView(model: model).followsMotionSettings(model.motion))
        hostingView.sizingOptions = []
        let container = NotchContainerView(content: hostingView, contentSize: layout.largestWindowSize)
        container.onVisibilityChange = { [weak self, weak model] visible in
            model?.isOnScreen = visible && self?.isShowing == true
        }
        dropRouter.model = model
        container.dropDelegate = dropRouter
        panel.contentView = container
        panel.keyHandler = { [weak model] event in model?.handleKey(event) ?? false }
        model.fitWindow = { [weak self, weak panel, weak model] state in
            guard let panel, let model else { return }
            panel.showsOverflowPopover = model.isShowingOverflowPopover
            panel.fit(model.layout, state: state)
            self?.syncVirtualVisibility(state: state)
            // A transition's end (the size asked for is the state it settled in) after the shortcut's reveal.
            if state == model.state { self?.hideAfterReveal() }
        }
        self.model = model
        self.panel = panel
        self.container = container
        // Attaching can immediately present a queued reset. Give it the real panel and fitWindow
        // callback first, so the initial strip gets its full height and full-screen reveal lifetime.
        model.modules = modules
        watchScrolls()
        updateDragWatcher()
    }

    /// Two-finger swipes on the open notch switch modules. A local monitor sees only scrolls delivered
    /// to this app's windows, so it costs nothing while the pointer is elsewhere.
    private func watchScrolls() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                // Also while closed: `handleScroll` marks a swipe that starts before the notch opens
                // so its rest doesn't switch modules.
                guard let self, let panel = self.panel, event.window === panel, let model = self.model else { return }
                let point = self.bodyPoint(screen: NSEvent.mouseLocation, layout: model.layout)
                model.handleScroll(event, at: point)
            }
            return event
        }
    }

    private func takeKeyFocus() {
        guard let panel else { return }
        // A non-activating panel still takes the old app's key window.
        if appToRestore == nil { appToRestore = NSWorkspace.shared.frontmostApplication }
        panel.allowsKey = true
        guard !panel.isKeyWindow else { return }
        if activatesForKeyFocus {
            NSApp.activate()
        }
        panel.makeKey()
        logger.info("Notch took key focus (isKey=\(panel.isKeyWindow), activated=\(self.activatesForKeyFocus))")
    }

    private func releaseKeyFocus() {
        guard let panel, panel.allowsKey || panel.isKeyWindow else { return }
        let wasKey = panel.isKeyWindow
        let app = wasKey ? appToRestore : nil
        appToRestore = nil
        panel.allowsKey = false
        if wasKey { panel.resignKey() }
        app?.activate(options: [])
        logger.info("Notch released key focus (wasKey=\(wasKey))")
    }
}

extension NotchWindowController {
    /// Converts a screen point (y up) to the expanded notch body: the body is centered on the notch
    /// and hangs from the top of the screen.
    private func bodyPoint(screen point: CGPoint, layout: NotchLayout) -> CGPoint {
        let bodyWidth = layout.bodySize(for: .expanded).width
        return CGPoint(
            x: point.x - (layout.geometry.notchRect.midX - bodyWidth / 2),
            y: layout.geometry.screenFrame.maxY - point.y
        )
    }
}
