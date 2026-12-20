import AppKit

extension NSScreen {
    /// The Mac's built-in display, if it is currently active (e.g. `nil` with the lid closed).
    public static var builtIn: NSScreen? {
        screens.first { CGDisplayIsBuiltin($0.displayID) != 0 }
    }

    public var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// The display PancakeNotch uses: the built-in one when there is one, otherwise the primary display
    /// (a desktop Mac's own screen, or the external one used with the lid closed).
    public static var notchScreen: NSScreen? {
        builtIn ?? screens.first
    }

    /// Notch geometry for this screen, or `nil` if it has no notch.
    /// Apple advises not to cache these values; recompute after screen-parameter changes.
    public var notchGeometry: NotchGeometry? {
        NotchGeometry(
            screenFrame: frame,
            safeAreaTop: safeAreaInsets.top,
            auxiliaryTopLeftWidth: auxiliaryTopLeftArea?.width,
            auxiliaryTopRightWidth: auxiliaryTopRightArea?.width,
            menuBarHeight: frame.maxY - visibleFrame.maxY
        )
    }

    /// Virtual notch geometry for a screen without a hardware notch, or `nil` while the menu bar hides.
    public var virtualNotchGeometry: NotchGeometry? {
        guard notchGeometry == nil else { return nil }
        return .virtual(in: frame, menuBarHeight: frame.maxY - visibleFrame.maxY)
    }
}
