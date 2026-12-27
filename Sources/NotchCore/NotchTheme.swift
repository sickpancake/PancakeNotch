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

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // A theme saved by a newer version that this one doesn't know reads as the default.
        theme = defaults.string(forKey: Self.key).flatMap(NotchTheme.init(rawValue:)) ?? .monochrome
    }
}

// Plain keys rather than `@Entry`: that macro's plugin ships only with Xcode (AGENTS.md).
private struct TranslucentBackdropKey: EnvironmentKey { static let defaultValue = false }
private struct FrostedSurfacesKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var hasTranslucentBackdrop: Bool {
        get { self[TranslucentBackdropKey.self] }
        set { self[TranslucentBackdropKey.self] = newValue }
    }
    /// The Frosted theme is drawn: cards and buttons get its panes and edges.
    var hasFrostedSurfaces: Bool {
        get { self[FrostedSurfacesKey.self] }
        set { self[FrostedSurfacesKey.self] = newValue }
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
/// under a tint that keeps white text readable. `fadeHeight` is how far the matte black reaches down
/// from the top edge before it has faded away (the notch passes its cutout).
public struct ThemeBackdrop: View {
    let theme: NotchTheme
    let fadeHeight: CGFloat
    /// Off-screen pictures can't draw AppKit views: the tint alone stands in for the blur.
    let isSnapshot: Bool
    /// Only Home's cards are dark enough for grey labels over a white window. Under the glass, every other
    /// page (and the missed-peeks strip) has the area below the cutout shaded instead.
    let shadesPage: Bool
    /// The panel's corners, for the glass and its bright edge.
    let radii: NotchRadii

    public init(theme: NotchTheme, fadeHeight: CGFloat = 0, isSnapshot: Bool = false, shadesPage: Bool = false,
                radii: NotchRadii = NotchRadii(top: 0, bottom: 0)) {
        self.radii = radii
        self.shadesPage = shadesPage
        self.theme = theme
        self.fadeHeight = fadeHeight
        self.isSnapshot = isSnapshot
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if theme == .liquidGlass {
                if isSnapshot {
                    Color.black.opacity(0.45) // how much the real glass darkens a white window
                } else {
                    // The notch's sides start inside its top curves; the glass's top corners hide above the screen.
                    GlassEffect(cornerRadius: radii.bottom)
                        .padding(.horizontal, radii.top)
                        .padding(.top, -2 * radii.bottom)
                }
            } else if isSnapshot {
                Color.black.opacity(0.34) // how much the real blur darkens a white window
            } else {
                BackdropEffect()
            }
            if theme == .frosted, fadeHeight > 0 {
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
                .padding(.top, fadeHeight / 2)
                .background(alignment: .top) { Color.black.frame(height: fadeHeight / 2) }
            } else {
                // Darkens the glass just enough for white text to keep its contrast over a white window.
                Color.black.opacity(0.3)
                Color.black.opacity(shadesPage ? 0.5 : 0).padding(.top, fadeHeight / 2)
                if fadeHeight > 0 {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.5),
                            .init(color: .black.opacity(0), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: fadeHeight)
                }
                // The bright edge glass catches, so the panel stands out from a dark desktop. The notch's
                // own outline clips the outer half.
                NotchShape(radii)
                    .stroke(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
            }
        }
        .accessibilityHidden(true)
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
