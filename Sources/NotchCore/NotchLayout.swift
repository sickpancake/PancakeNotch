import CoreGraphics

/// Corner radii of the notch outline. See `NotchShape`.
public struct NotchRadii: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat

    public init(top: CGFloat, bottom: CGFloat) {
        self.top = top
        self.bottom = bottom
    }
}

/// How tall the open panel is: the usual size, a bit taller (the Shelf's Convert row), or tall (the
/// Shelf's editor and preview). See `NotchViewModel.setPanelHeight`.
public enum PanelHeight: Int, Comparable, Sendable {
    case regular, medium, tall

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Sizes for each notch state and the frame of the window that hosts them, derived from the
/// runtime notch geometry (never hard-coded per Mac model).
public struct NotchLayout: Equatable, Sendable {
    /// Largest size of the expanded panel body (excluding the top ears).
    public static let maxExpandedBodySize = CGSize(width: 600, height: 180)
    /// Height of the in-between panel (the Shelf's Convert row).
    public static let mediumExpandedBodyHeight: CGFloat = 228
    /// Height of the taller expanded panel a module can ask for (the Shelf's editor and preview).
    public static let tallExpandedBodyHeight: CGFloat = 360
    /// Transparent margin around the expanded panel so its shadow isn't clipped.
    public static let shadowPadding: CGFloat = 44
    /// The least of it kept at the sides on a screen too narrow for all of it (the practice notch).
    static let minimumSideShadowPadding: CGFloat = 24
    /// Height of the strip a module can show under the compact notch for a moment (the new song).
    public static let peekStripHeight: CGFloat = 24

    public let geometry: NotchGeometry
    var previewTitleWidth: CGFloat?
    var isPreview: Bool { previewTitleWidth != nil }

    /// The desktop preview has no camera to avoid. Its middle only needs room for a module title.
    public var bandCenterWidth: CGFloat { previewTitleWidth ?? geometry.notchRect.width }

    /// How tall the expanded panel is (see `NotchViewModel.setPanelHeight`).
    public var panelHeight: PanelHeight
    /// The compact notch shows a module's peek strip under it (see `NotchViewModel.peek`).
    public var isPeeking: Bool
    /// The expanded notch carries the missed-peeks strip in a 24 pt foot under its unchanged page.
    public var showsMissedPeekStrip = false

    /// The expanded panel is the tall version (see `NotchViewModel.setTall`).
    public var isTall: Bool {
        get { panelHeight == .tall }
        set { panelHeight = newValue ? .tall : .regular }
    }

    public init(geometry: NotchGeometry, panelHeight: PanelHeight = .regular, isPeeking: Bool = false) {
        self.geometry = geometry
        self.panelHeight = panelHeight
        self.isPeeking = isPeeking
    }

    public init(geometry: NotchGeometry, isTall: Bool, isPeeking: Bool = false) {
        self.init(geometry: geometry, panelHeight: isTall ? .tall : .regular, isPeeking: isPeeking)
    }

    public func radii(for state: NotchState) -> NotchRadii {
        switch state {
        // No top ears when closed: everything drawn stays inside the hardware cutout, where black is invisible.
        case .closed: NotchRadii(top: 0, bottom: 14)
        case .compact: NotchRadii(top: 6, bottom: isPeeking ? 16 : 14)
        case .expanded: NotchRadii(top: 18, bottom: 26)
        }
    }

    /// Leave room for a module's icon and count even when they share an ear with "+n".
    public var compactEarWidth: CGFloat { max(44, geometry.notchRect.height + 6) }

    /// Width kept at the outer edge of an ear for the "+n" overflow count (see `NotchViewModel.earOverflow`).
    public static let earCountWidth: CGFloat = 14

    /// Room taken from a module's ear by the "+n" count beside it: `earCountWidth` in the ear that shows
    /// it, 0 otherwise. Set only on the layout handed to that ear's module; never changes the outline.
    public var compactEarReserve: CGFloat = 0

    /// Width a module's ear content is laid out at: the ear, less the "+n" count's room when it shares it.
    public var compactEarContentWidth: CGFloat { compactEarWidth - compactEarReserve }

    /// Size of the notch body (the part below the ears) for a state.
    public func bodySize(for state: NotchState) -> CGSize {
        let notch = geometry.notchRect.size
        switch state {
        case .closed:
            return notch
        case .compact:
            let peek = isPeeking ? Self.peekStripHeight : 0
            return CGSize(width: notch.width + 2 * compactEarWidth, height: geometry.compactHeight + peek)
        case .expanded:
            let available = geometry.screenFrame.width - 2 * (Self.minimumSideShadowPadding + radii(for: .expanded).top)
            let width = max(notch.width, min(Self.maxExpandedBodySize.width, available))
            // A taller panel keeps a third of the screen free below it.
            let taller: CGFloat = switch panelHeight {
            case .regular: Self.maxExpandedBodySize.height
            case .medium: Self.mediumExpandedBodyHeight
            case .tall: Self.tallExpandedBodyHeight
            }
            let height = max(min(taller, geometry.screenFrame.height * 2 / 3), Self.maxExpandedBodySize.height)
            return CGSize(width: width, height: max(notch.height, height))
        }
    }

    /// Size of the full outline (body plus ears) for a state, i.e. the `NotchShape` frame.
    public func shapeSize(for state: NotchState) -> CGSize {
        let body = bodySize(for: state)
        let strip: CGFloat = state == .expanded && showsMissedPeekStrip ? Self.peekStripHeight : 0
        return CGSize(width: body.width + 2 * radii(for: state).top, height: body.height + strip)
    }

    /// The biggest window any state needs, tall panel and the missed-peeks foot included; the notch view is
    /// laid out at this size once.
    public var largestWindowSize: CGSize {
        var tall = NotchLayout(geometry: geometry, panelHeight: .tall)
        tall.showsMissedPeekStrip = true
        return NotchState.allCases.map { tall.windowFrame(for: $0).size }.reduce(.zero) {
            CGSize(width: max($0.width, $1.width), height: max($0.height, $1.height))
        }
    }

    /// Top-left corner of a state's notch body inside the hosted content, which is laid out at
    /// `largestWindowSize` with the notch top-centred (y down).
    public func bodyOrigin(for state: NotchState) -> CGPoint {
        CGPoint(x: (largestWindowSize.width - bodySize(for: state).width) / 2, y: 0)
    }

    /// The notch outline on screen for a state: the window frame without the shadow margin.
    /// This is what the pointer hovers.
    public func outlineFrame(for state: NotchState) -> CGRect {
        let window = windowFrame(for: state)
        let padding = shadowPadding(for: state)
        return CGRect(
            x: window.minX + padding.width, y: window.minY + padding.height,
            width: window.width - 2 * padding.width, height: window.height - padding.height
        )
    }

    /// Room for the shadow at each side and below. The sides give way first, so the notch keeps its width.
    private func shadowPadding(for state: NotchState) -> CGSize {
        guard state == .expanded else { return .zero }
        let free = (geometry.screenFrame.width - shapeSize(for: state).width) / 2
        return CGSize(width: max(Self.minimumSideShadowPadding, min(Self.shadowPadding, free)), height: Self.shadowPadding)
    }

    /// The pointer is on the notch outline for a state (see `area(_:contains:)`).
    public func outline(for state: NotchState, contains point: CGPoint) -> Bool {
        Self.area(outlineFrame(for: state), contains: point)
    }

    /// `CGRect.contains` for an area hanging from the top of the screen, with its top edge included: a
    /// pointer pushed against the top of the screen sits exactly there (y == the screen's maxY).
    static func area(_ frame: CGRect, contains point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }

    /// Window frame for a state: just the outline (plus shadow room when expanded), centered on the
    /// notch and touching the top of the screen, so the window never covers more than it shows.
    public func windowFrame(for state: NotchState) -> CGRect {
        let shape = shapeSize(for: state)
        let padding = shadowPadding(for: state)
        let width = shape.width + 2 * padding.width
        let height = shape.height + padding.height
        return CGRect(
            x: geometry.notchRect.midX - width / 2,
            y: geometry.screenFrame.maxY - height,
            width: width,
            height: height
        )
    }
}
