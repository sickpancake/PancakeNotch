import AppKit
import Observation
import SwiftUI

/// How the open notch's background looks (issue #166); the app window stays monochrome. The closed
/// notch and its ears are pure black in every theme, so they keep matching the camera cutout.
public enum NotchTheme: String, CaseIterable, Sendable {
    /// Solid black: the look PancakeNotch has always had, and the default.
    case monochrome
    /// Matte black at the cutout, fading down into a soft, see-through blur.
    case frosted
    /// The Mac's Liquid Glass (macOS 26); on older Macs it draws as `frosted`.
    case liquidGlass

    /// Whether this Mac can draw real Liquid Glass.
    public static var supportsLiquidGlass: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// What is drawn. Reduce Transparency and Increase Contrast turn every theme solid, and a Mac
    /// without Liquid Glass gets the frosted look in its place.
    public func resolved(reduceTransparency: Bool, increaseContrast: Bool,
                         supportsLiquidGlass: Bool = NotchTheme.supportsLiquidGlass) -> NotchTheme {
        if reduceTransparency || increaseContrast { return .monochrome }
        if self == .liquidGlass, !supportsLiquidGlass { return .frosted }
        return self
    }
}

/// The chosen theme, saved in the standard defaults.
@MainActor
@Observable
public final class ThemeSettings {
    public static let shared = ThemeSettings()

    static let key = "theme"

    public var theme: NotchTheme {
        didSet { defaults.set(theme.rawValue, forKey: Self.key) }
    }

    /// How much of the desktop Liquid Glass lets through, in percent (the slider under Notch › Theme).
    public var glassTransparency: Double {
        didSet { defaults.set(glassTransparency, forKey: Self.glassTransparencyKey) }
    }

    /// The clearest that still keeps grey labels readable over a white window (`NotchThemeTests`).
    public static let defaultGlassTransparency = 50.0
    static let glassTransparencyKey = "glassTransparency"

    /// How strongly the glass is darkened: 1 by default, 0 for bare glass, 2 at the dark end.
    public var glassShade: Double { 2 - glassTransparency / 50 }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // A theme saved by a newer version that this one doesn't know reads as the default.
        theme = defaults.string(forKey: Self.key).flatMap(NotchTheme.init(rawValue:)) ?? .monochrome
        let saved = defaults.object(forKey: Self.glassTransparencyKey) as? Double
        glassTransparency = saved.map { min(max($0, 0), 100) } ?? Self.defaultGlassTransparency
    }
}

// Plain keys rather than `@Entry`: that macro's plugin ships only with Xcode (AGENTS.md).
private struct SurfaceThemeKey: EnvironmentKey { static let defaultValue = NotchTheme.monochrome }
private struct GlassShadeKey: EnvironmentKey { static let defaultValue = 1.0 }

extension EnvironmentValues {
    /// The theme drawn behind the content: cards and buttons take its panes and edges.
    var surfaceTheme: NotchTheme {
        get { self[SurfaceThemeKey.self] }
        set { self[SurfaceThemeKey.self] = newValue }
    }
    /// `ThemeSettings.glassShade`, for the glass tiles' smoke.
    var glassShade: Double {
        get { self[GlassShadeKey.self] }
        set { self[GlassShadeKey.self] = newValue }
    }
}

/// The edge a card or button takes on a see-through panel: a hairline on frost, and on glass a rim that
/// catches light at two opposite corners, like Control Center's tiles.
struct SurfaceEdge<S: InsettableShape>: View {
    let shape: S
    @Environment(\.surfaceTheme) private var theme

    init(_ shape: S) { self.shape = shape }

    var body: some View {
        switch theme {
        case .monochrome: EmptyView()
        case .frosted: shape.strokeBorder(.white.opacity(0.12))
        case .liquidGlass:
            shape.strokeBorder(LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.42), location: 0),
                    .init(color: .white.opacity(0.14), location: 0.4),
                    .init(color: .white.opacity(0.14), location: 0.65),
                    .init(color: .white.opacity(0.32), location: 1),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
        }
    }
}

/// A see-through panel's drop shadow: one, cast by the panel's outline with the inside cut out. A shadow on the
/// panel itself falls from every layer, which shows through the see-through surface as smudges.
struct OutlineShadow: View {
    let shape: NotchShape

    var body: some View {
        shape.fill(.black)
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            .overlay { shape.fill(.black).blendMode(.destinationOut) }
            .compositingGroup()
            .allowsHitTesting(false)
    }
}

/// The surface behind a themed panel: the desktop behind the window, blurred or seen through glass,
/// under a tint that keeps white text readable.
public struct ThemeBackdrop: View {
    let theme: NotchTheme
    /// The camera cutout at the top center. It stays black; the frost fades down from it.
    let cutout: CGSize
    /// Off-screen pictures can't draw AppKit views: a plain shade stands in for the blur or the glass.
    let isSnapshot: Bool
    /// Home's cards bring their own smoked glass. Every other page (and the missed-peeks strip) puts its
    /// labels right on the panel, so there the glass itself is a little darker.
    let shadesPage: Bool
    /// `ThemeSettings.glassShade`.
    let glassShade: Double
    /// The panel's corners, for the glass and its bright edge.
    let radii: NotchRadii

    public init(theme: NotchTheme, cutout: CGSize = .zero, isSnapshot: Bool = false, shadesPage: Bool = false,
                glassShade: Double = 1, radii: NotchRadii = NotchRadii(top: 0, bottom: 0)) {
        self.radii = radii
        self.shadesPage = shadesPage
        self.glassShade = glassShade
        self.theme = theme
        self.cutout = cutout
        self.isSnapshot = isSnapshot
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if theme == .liquidGlass { glass } else { frost }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var frost: some View {
        if isSnapshot {
            Color.black.opacity(0.34) // how much the real blur darkens a white window
        } else {
            BackdropEffect()
        }
        // One fade under the cutout, the same on every page so nothing jumps between them: matte
        // black easing into a grey blur, still dark enough for grey labels over a white window.
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: Color(white: 0.06).opacity(0.78), location: 0.5),
                .init(color: Color(white: 0.12).opacity(0.64), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .padding(.top, cutout.height)
        .background(alignment: .top) { Color.black.frame(height: cutout.height) }
    }

    @ViewBuilder private var glass: some View {
        // Apple's glass always blurs. Past 75% transparency it thins out over the desktop itself, so the
        // last stretch of the slider gets sharp instead of only brighter.
        let clearness = max(0, 1 - 2 * glassShade)
        ZStack {
            if isSnapshot {
                Color.black.opacity(0.45) // how much the real glass darkens a white window
            } else {
                // As wide as the notch's top curves: the glass draws a dark hairline around itself, which would
                // cut through them if it started at the notch's sides. Its top corners hide above the screen.
                GlassEffect(cornerRadius: radii.bottom)
                    .padding(.top, -2 * radii.bottom)
            }
            // Takes the same amount of light off every color. A black tint would mix grey into the desktop's
            // colors; this darkens a white window as much and leaves them vivid, as Control Center does.
            Color(white: 1 - (shadesPage ? 0.23 : 0.14) * glassShade).blendMode(.plusDarker)
            // Lifts only what is nearly black, so the glass still shows over a dark desktop.
            Color(white: 0.06).blendMode(.lighten)
        }
        .opacity(1 - 0.65 * clearness)
        // The thinned glass dims less by itself: this keeps white text visible.
        Color.black.opacity(0.15 * clearness)
        // Shades the row of tabs, where the glass meets the screen's black edge and the cutout.
        LinearGradient(colors: [.black.opacity(0.25 + 0.25 * glassShade), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
            .frame(height: cutout.height * 2)
        // The cutout stays black, as in the closed notch, with a soft shade that seats it in the glass.
        let corner = min(14, cutout.height / 2)
        UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous)
            .fill(.black)
            .frame(width: cutout.width, height: cutout.height)
            .shadow(color: .black.opacity(0.5), radius: 12)
        // The bright edge glass catches, so the panel stands out from a dark desktop. The notch's
        // own outline clips the outer half.
        NotchShape(radii)
            .stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
    }
}

/// The desktop behind the window, blurred. The window server draws it, so it costs nothing while the
/// picture behind stays still.
private struct BackdropEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active // the notch's panel never becomes the active window
        return blur
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// The Mac's Liquid Glass. It bends what is behind the window by itself, so it needs no blur under it.
private struct GlassEffect: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        // Release builds use the macOS 15 SDK, which doesn't declare this macOS 26 class.
        guard let glass = NSClassFromString("NSGlassEffectView") as? NSView.Type else { return NSView() }
        return glass.init()
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard view.responds(to: NSSelectorFromString("setCornerRadius:")) else { return }
        view.setValue(cornerRadius, forKey: "cornerRadius")
    }
}
