import AppKit

/// Borderless, transparent, non-activating panel that floats above the menu bar on every Space.
final class NotchPanel: NSPanel {
    // AppKit excludes the window's maxY, but a drag pushed to the screen edge lands exactly there.
    static let topOutset: CGFloat = 1

    var preparesForDrop = false
    /// Expands the compact window symmetrically to host the ear overflow popover without clipping it.
    var showsOverflowPopover = false

    static func frame(for layout: NotchLayout, state: NotchState, preparesForDrop: Bool = false,
                      showsOverflowPopover: Bool = false) -> CGRect {
        var frame = layout.windowFrame(for: state)
        if preparesForDrop, state != .expanded {
            // Finder chooses a destination at the event location, not the cursor's later warped location.
            let open = layout.outlineFrame(for: .expanded)
            frame.origin.x = open.minX
            frame.size.width = open.width
        } else if showsOverflowPopover, state == .compact {
            // The tallest window any panel height needs, so a long list of hidden modules isn't cut off.
            let largest = layout.largestWindowSize
            let width = max(frame.width, largest.width)
            let height = max(frame.height, largest.height)
            frame = CGRect(
                x: layout.geometry.notchRect.midX - width / 2,
                y: layout.geometry.screenFrame.maxY - height,
                width: width,
                height: height
            )
        }
        frame.size.height += topOutset
        return frame
    }

    func fit(_ layout: NotchLayout, state: NotchState) {
        let target = Self.frame(for: layout, state: state, preparesForDrop: preparesForDrop,
                                showsOverflowPopover: showsOverflowPopover)
        if frame != target { setFrame(target, display: true) }
    }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .mainMenu + 3
        // `.transient`: Mission Control hides the notch instead of leaving it drawn over its window
        // thumbnails (a drag touching the top edge can start Mission Control mid-drop).
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        // The app is almost never the front one, and macOS then hides every tooltip in the notch.
        allowsToolTipsWhenApplicationIsInactive = true
        appearance = NSAppearance(named: .darkAqua)
    }

    /// Lets the panel take keyboard focus; only switched on after a click inside a module.
    var allowsKey = false

    /// Handles key presses while the panel has focus; returns `true` if handled.
    var keyHandler: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { allowsKey }

    /// Called when another window takes the keyboard.
    var onResignKey: (@MainActor () -> Void)?

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyHandler?(event) == true { return }
        super.sendEvent(event)
    }
    override var canBecomeMain: Bool { false }
}
