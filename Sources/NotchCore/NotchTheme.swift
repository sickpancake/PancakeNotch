import AppKit
import Observation
import SwiftUI

/// How the open notch and the app window's background look (issue #166). The closed notch and its
/// ears are pure black in every theme, so they keep matching the camera cutout.
public enum NotchTheme: String, CaseIterable, Sendable {
    /// Solid black: the look PancakeNotch has always had, and the default.
    case monochrome
    /// Matte black at the cutout, fading down into a blurred, see-through white.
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
    /// The Frosted theme is drawn: cards and buttons take its top-to-bottom fade.
    var hasFrostedSurfaces: Bool {
        get { self[FrostedSurfacesKey.self] }
        set { self[FrostedSurfacesKey.self] = newValue }
    }
}

/// A frosted pane's fill: the theme's own fade in small, darker at the top and paler at the bottom.
struct FrostedFill: ShapeStyle {
    /// A card holds grey labels, so it stays darker than a button, which holds white ones.
    var isCard = false
    var isHovered = false

    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        let lift = isHovered ? 0.07 : 0
        return LinearGradient(
            colors: isCard
                ? [Color(white: 0.04 + lift).opacity(0.88), Color(white: 0.14 + lift).opacity(0.66)]
                : [.white.opacity(0.09 + lift), .white.opacity(0.24 + lift)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

/// The surface behind a themed panel: the desktop behind the window, blurred or seen through glass,
/// under a tint that keeps white text readable. `fadeHeight` is how far the matte black reaches down
/// from the top edge before it has faded away (the notch passes its cutout; the app window, 0).
public struct ThemeBackdrop: View {
    let theme: NotchTheme
    let fadeHeight: CGFloat
    /// Off-screen pictures can't draw AppKit views: the tint alone stands in for the blur.
    let isSnapshot: Bool
    /// A module's page has no cards of its own to darken (Home's do): the area below the cutout is
    /// shaded so its grey labels stay readable over a white window.
    let shadesPage: Bool

    public init(theme: NotchTheme, fadeHeight: CGFloat = 0, isSnapshot: Bool = false, shadesPage: Bool = false) {
        self.shadesPage = shadesPage
        self.theme = theme
        self.fadeHeight = fadeHeight
        self.isSnapshot = isSnapshot
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if !isSnapshot { BackdropEffect(isGlass: theme == .liquidGlass) }
            if theme == .frosted, fadeHeight > 0 {
                // One even fade under the cutout: matte black down to a pale, lightly tinted blur.
                LinearGradient(colors: [.black, Color(white: 0.33).opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    .padding(.top, fadeHeight / 2)
                    .background(alignment: .top) { Color.black.frame(height: fadeHeight / 2) }
                // A module's page keeps the fade, held dark enough for its grey labels.
                LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.46)], startPoint: .top, endPoint: .bottom)
                    .opacity(shadesPage ? 1 : 0)
                    .padding(.top, fadeHeight / 2)
            } else {
                // Darkens whatever is behind, so white text keeps its contrast over a bright desktop.
                Color.black.opacity(0.68)
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0), location: 0),
                        .init(color: .white.opacity(theme == .liquidGlass ? 0.02 : 0.09), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                Color.black.opacity(shadesPage ? 0.6 : 0).padding(.top, fadeHeight / 2)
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
            }
        }
        .accessibilityHidden(true)
    }
}

/// The desktop behind the window, blurred (or through Liquid Glass on macOS 26). The window server
/// draws it, so it costs nothing while the picture behind stays still.
private struct BackdropEffect: NSViewRepresentable {
    let isGlass: Bool

    func makeNSView(context: Context) -> NSView {
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active // the notch's panel never becomes the active window
        // Glass only bends what its own window draws, and the app window is solid black: it sits
        // on the blurred desktop so it has something to show.
        // Release builds use the macOS 15 SDK, which doesn't declare this macOS 26 class.
        if isGlass, #available(macOS 26, *), let glass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = glass.init(frame: blur.bounds)
            glass.autoresizingMask = [.width, .height]
            blur.addSubview(glass)
        }
        return blur
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
