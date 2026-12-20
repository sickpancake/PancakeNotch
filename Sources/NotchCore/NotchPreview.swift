import AppKit
import SwiftUI

/// A working miniature of the notch for the app window: hover or click it to try the current behavior
/// settings, drop files on it, click and right-click what's inside, switch between its modules. It runs its own model, separate
/// from the real notch, hosted the same way as the real one (AppKit drops, keys while focused).
public struct NotchPreview: View {
    private let behavior: NotchBehavior
    private let modules: [any NotchModule]
    private let homeLayout: HomeLayout?
    private let onStateChange: ((NotchState, _ byClick: Bool) -> Void)?
    private let onHomeEvent: ((NotchHomeEvent) -> Void)?
    private let startState: NotchState?
    @State private var host: NotchPreviewHost

    /// - Parameters:
    ///   - behavior: hover delays and haptics, normally the user's current settings.
    ///   - screenWidth: width of the pretend screen; the expanded panel is clamped to it.
    ///   - modules: what the preview shows inside (e.g. a practice Shelf); empty shows the placeholder.
    ///   - arrangement: module ranking and navigation, normally the user's, so the settings can be tried.
    ///   - homeLayout: Home's widgets for this preview; the default when nil.
    ///   - acceptsDragSource: which drags may drop in, by their source (`nil` for other apps). By
    ///     default every drag, so files dragged from inside the app window land too.
    ///   - onStateChange: called when the preview opens, shrinks or closes (lessons), and whether a
    ///     click (or Esc) did it.
    ///   - onHomeEvent: called when Home comes up or a widget opens its module (lessons).
    ///   - startState: a state to go to on appearing (off-screen snapshots).
    public init(
        behavior: NotchBehavior,
        screenWidth: CGFloat = 640,
        modules: [any NotchModule] = [],
        arrangement: ModuleArrangement? = nil,
        homeLayout: HomeLayout? = nil,
        acceptsDragSource: @escaping @MainActor (Any?) -> Bool = { _ in true },
        onStateChange: ((NotchState, _ byClick: Bool) -> Void)? = nil,
        onHomeEvent: ((NotchHomeEvent) -> Void)? = nil,
        startState: NotchState? = nil
    ) {
        self.onHomeEvent = onHomeEvent
        self.behavior = behavior
        self.modules = modules
        self.homeLayout = homeLayout
        self.onStateChange = onStateChange
        self.startState = startState
        _host = State(initialValue: NotchPreviewHost(
            behavior: behavior,
            screenWidth: screenWidth,
            arrangement: arrangement,
            homeLayout: homeLayout,
            acceptsDragSource: acceptsDragSource
        ))
    }

    /// Size the preview takes while resting: room for the open panel and its shadow. It grows while a
    /// module shows its taller panel (e.g. a Shelf item opened), and shrinks back after.
    public static func restingSize(screenWidth: CGFloat) -> CGSize {
        NotchPreviewHost.layout(screenWidth: screenWidth).windowFrame(for: .expanded).size
    }

    public var body: some View {
        let model = host.model
        NotchPreviewRepresentable(host: host)
            .frame(width: host.width, height: host.height, alignment: .top)
            .onChange(of: behavior, initial: true) { model.behavior = behavior }
            .onChange(of: modules.map(ObjectIdentifier.init), initial: true) { model.modules = modules }
            .onChange(of: model.state) { onStateChange?(model.state, model.lastChangeWasClick) }
            .onAppear {
                model.onHomeEvent = onHomeEvent
                if let startState { model.transition(to: startState) }
            }
            // Gone from the page: let go of the module (closes its menus) and settle.
            .onDisappear {
                model.onHomeEvent = nil
                model.reset()
                model.modules = []
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Notch preview"))
    }
}

/// Owns the preview's model and its AppKit view, and maps the real pointer onto the pretend screen.
@MainActor
@Observable
final class NotchPreviewHost {
    let model: NotchViewModel
    let width: CGFloat
    /// Height of the preview on the page: the open panel's, or the tall panel's while it shows.
    private(set) var height: CGFloat
    @ObservationIgnored let router: NotchDropRouter
    @ObservationIgnored weak var view: NotchContainerView?
    @ObservationIgnored private var mouseMonitor: Any?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var scrollMonitor: Any?
    @ObservationIgnored private let restingHeight: CGFloat

    static func layout(screenWidth: CGFloat) -> NotchLayout {
        NotchLayout(geometry: NotchGeometry.simulated(in: CGRect(x: 0, y: 0, width: screenWidth, height: 400)))
    }

    init(behavior: NotchBehavior, screenWidth: CGFloat, arrangement: ModuleArrangement?, homeLayout: HomeLayout? = nil,
         acceptsDragSource: @escaping @MainActor (Any?) -> Bool) {
        let layout = Self.layout(screenWidth: screenWidth)
        router = NotchDropRouter(acceptsSource: acceptsDragSource)
        restingHeight = layout.windowFrame(for: .expanded).height
        height = restingHeight
        width = layout.largestWindowSize.width
        // The model needs the pointer before `self` exists: it asks through a reference filled in below.
        let reference = HostReference()
        let home = HomeSettings()
        if let homeLayout { home.layout = homeLayout }
        model = NotchViewModel(
            layout: layout,
            behavior: behavior,
            arrangement: arrangement,
            home: home,
            pointerLocation: { reference.host?.pointerOnPretendScreen() ?? .zero },
            isMissionControlActive: { false }
        )
        reference.host = self
        model.isOnScreen = false
        model.homeLeavesOutMissing = true
        router.model = model
        model.fitWindow = { [weak self] state in self?.fit(state) }
        model.requestKeyFocus = { [weak self] in self?.takeKeyFocus() }
        model.releaseKeyFocus = { [weak self] in self?.releaseKeyFocus() }
        model.hasKeyFocus = { [weak self] in
            guard let self, let view = self.view, let window = view.window else { return false }
            return window.isKeyWindow && self.isFocused(in: window, view: view)
        }
    }

    /// Grows the preview with the tall panel, and shrinks it back once the panel has.
    private func fit(_ state: NotchState) {
        let needed = max(restingHeight, model.layout.windowFrame(for: state).height)
        guard needed != height else { return }
        withAnimation(NotchViewModel.tallAnimation) { height = needed }
    }

    /// The real pointer in the pretend screen's coordinates (y up), so "is the pointer still on the
    /// notch?" checks see where it really is. The notch hangs from the top centre of the view.
    private func pointerOnPretendScreen() -> CGPoint {
        guard let view, let window = view.window else { return CGPoint(x: -10_000, y: -10_000) }
        let point = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let screen = model.layout.geometry.screenFrame
        let top = view.isFlipped ? view.bounds.minY : view.bounds.maxY
        let below = view.isFlipped ? point.y - top : top - point.y
        return CGPoint(x: screen.midX + point.x - view.bounds.midX, y: screen.maxY - below)
    }

    // MARK: Keys and clicks in the host window

    private func takeKeyFocus() {
        guard let view, let window = view.window else { return }
        if !(window.firstResponder.map { ($0 as? NSView)?.isDescendant(of: view) ?? false } ?? false) {
            window.makeFirstResponder(view)
        }
    }

    private func releaseKeyFocus() {
        guard let view, let window = view.window, isFocused(in: window, view: view) else { return }
        window.makeFirstResponder(nil)
    }

    private func isFocused(in window: NSWindow, view: NSView) -> Bool {
        (window.firstResponder as? NSView)?.isDescendant(of: view) ?? false
    }

    /// Watches the preview's window while it's in one: keys go to the notch first while it has focus
    /// (like the real notch panel), and a click elsewhere in the window counts as clicking away.
    /// Event monitors only; nothing runs between events.
    func windowChanged() {
        removeMonitors()
        guard let view, view.window != nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self, let view = self.view, let window = view.window, event.window === window,
                      self.isFocused(in: window, view: view), self.model.state == .expanded else { return false }
                return self.model.handleKey(event)
            }
            return handled ? nil : event
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let view = self.view, let window = view.window, event.window === window else { return }
                let point = view.convert(event.locationInWindow, from: nil)
                if !view.bounds.contains(point) {
                    self.model.modules.forEach { $0.clickedOutsidePreview() }
                    self.releaseKeyFocus()
                }
            }
            return event
        }
        // Two-finger swipes on the open preview switch modules, like on the real notch.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let view = self.view, let window = view.window, event.window === window,
                      self.model.state == .expanded else { return }
                let point = view.convert(event.locationInWindow, from: nil)
                guard view.bounds.contains(point) else { return }
                self.model.handleScroll(event, at: self.bodyPoint(viewPoint: point, in: view))
            }
            return event
        }
    }

    /// A point in the preview view to notch-body coordinates (origin at the body's top-left, y down).
    private func bodyPoint(viewPoint point: CGPoint, in view: NSView) -> CGPoint {
        let top = view.isFlipped ? view.bounds.minY : view.bounds.maxY
        let below = view.isFlipped ? point.y - top : top - point.y
        let bodyWidth = model.layout.bodySize(for: .expanded).width
        return CGPoint(x: point.x - (view.bounds.midX - bodyWidth / 2), y: below)
    }

    func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        keyMonitor = nil
        mouseMonitor = nil
        scrollMonitor = nil
    }
}

@MainActor
private final class HostReference {
    weak var host: NotchPreviewHost?
}

/// The preview's AppKit side: the same drop-target container the real notch uses, hosting `NotchView`.
private struct NotchPreviewRepresentable: NSViewRepresentable {
    let host: NotchPreviewHost

    func makeNSView(context: Context) -> NotchContainerView {
        let hosting = NSHostingView(rootView: NotchView(model: host.model).followsMotionSettings(host.model.motion))
        hosting.sizingOptions = []
        let container = NotchContainerView(content: hosting, contentSize: host.model.layout.largestWindowSize)
        container.dropDelegate = host.router
        container.acceptsKeyFocus = true
        container.onVisibilityChange = { [weak host] visible in host?.model.isOnScreen = visible }
        // Draws only inside the preview, like the real notch window clips to its frame.
        container.clipsToBounds = true
        container.onWindowChange = { [weak host, weak container] in
            host?.view = container
            host?.windowChanged()
        }
        host.view = container
        return container
    }

    func makeCoordinator() -> NotchPreviewHost { host }

    func updateNSView(_ view: NotchContainerView, context: Context) {}

    static func dismantleNSView(_ view: NotchContainerView, coordinator: NotchPreviewHost) {
        view.onWindowChange = nil
        view.onVisibilityChange = nil
        coordinator.model.isOnScreen = false
        coordinator.removeMonitors()
    }
}
