import NotchCore
import SwiftUI

/// Picks the theme (issue #166): three tiles, each a small picture of the open notch in that look.
/// While Reduce transparency or Increase contrast is on, every theme draws solid and a row says so.
struct ThemeCard: View {
    @Bindable var themes: ThemeSettings = .shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSolid: Bool { reduceTransparency || contrast == .increased }

    var body: some View {
        SettingsCard(header: String(localized: "Theme"), footer: footer) {
            HStack(spacing: 12) {
                ForEach(NotchTheme.allCases, id: \.self) { theme in
                    ThemeTile(theme: theme, isSelected: themes.theme == theme, glassShade: themes.glassShade) { themes.theme = theme }
                }
            }
            .padding(.horizontal, AppMetrics.cardInset)
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Theme"))
            .searchTarget("notch.theme")
            if isSolid {
                SettingsRow(
                    title: String(localized: "Showing solid black for now"),
                    subtitle: reduceTransparency
                        ? String(localized: "Reduce transparency is on in your Mac's Accessibility settings, so see-through themes stay solid. Your choice is kept for when it's off.")
                        : String(localized: "Increase contrast is on in your Mac's Accessibility settings, so see-through themes stay solid. Your choice is kept for when it's off.")
                ) {
                    Button { HelpLinks.openDisplayAccessibilitySettings() } label: {
                        Label(String(localized: "Open Accessibility"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
                .transition(.opacity)
            } else if themes.theme == .liquidGlass, NotchTheme.supportsLiquidGlass {
                SliderRow(
                    title: String(localized: "Transparency"),
                    subtitle: String(localized: "How much of what's behind shows through the blur. Clearer glass makes small grey text harder to read over white windows."),
                    value: $themes.glassTransparency,
                    range: 0...100,
                    recommended: ThemeSettings.defaultGlassTransparency,
                    label: { ($0 / 100).formatted(.percent.precision(.fractionLength(0))) }
                )
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: themes.theme)
        .animation(.easeInOut(duration: 0.15), value: isSolid)
    }

    private var footer: String {
        switch themes.theme {
        case .monochrome:
            String(localized: "Solid black, the way PancakeNotch has always looked.")
        case .frosted:
            String(localized: "The open notch fades from matte black into a soft blur of what's behind it. The closed notch stays black.")
        case .liquidGlass where NotchTheme.supportsLiquidGlass:
            String(localized: "The open notch uses Liquid Glass. The closed notch stays black.")
        case .liquidGlass:
            String(localized: "Liquid Glass needs macOS 26 or later. On this Mac it shows as Frosted until you update.")
        }
    }
}

private struct ThemeTile: View {
    let theme: NotchTheme
    let isSelected: Bool
    let glassShade: Double
    let choose: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                ThemeSwatch(theme: theme, glassShade: glassShade)
                    .frame(height: 58)
                    .clipShape(.rect(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(isSelected ? AppPalette.ink : AppPalette.hairlineStrong, lineWidth: isSelected ? 1.5 : 1)
                    }
                HStack(spacing: 5) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.app(size: 10, weight: .bold))
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                    Text(theme.title)
                        .font(.app(size: 12, weight: .semibold))
                }
                .foregroundStyle(isSelected ? AppPalette.primaryText : AppPalette.secondaryText)
            }
            // 2 pt less below: the name's line box already leaves that much under its letters.
            .padding([.horizontal, .top], 6)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(isHovered && !isSelected ? AppPalette.hover : .clear, in: .rect(cornerRadius: 13, style: .continuous))
            .contentShape(.rect(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .help(theme.help)
        .accessibilityLabel(Text(theme.title))
        .accessibilityHint(Text(theme.help))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A small open notch over a pretend desktop, in the theme's look.
private struct ThemeSwatch: View {
    let theme: NotchTheme
    let glassShade: Double

    var body: some View {
        ZStack(alignment: .top) {
            // A desktop bright enough to show what the theme lets through.
            LinearGradient(colors: [Color(white: 0.62), Color(white: 0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                if theme == .monochrome {
                    Color.black
                } else {
                    ThemeBackdrop(theme: theme, cutout: CGSize(width: 36, height: 8), isSnapshot: true, glassShade: glassShade,
                                  radii: NotchRadii(top: 0, bottom: 9))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Capsule().fill(.white).frame(width: 34, height: 3.5)
                    Capsule().fill(.white.opacity(0.6)).frame(width: 22, height: 3.5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 9)
                .padding(.top, 8)
            }
            .frame(height: 40)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous))
            .overlay {
                if theme == .frosted {
                    // The thin light edge along the frost.
                    UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
            .padding(.horizontal, 14)
        }
        .accessibilityHidden(true)
    }
}

extension NotchTheme {
    var title: String {
        switch self {
        case .monochrome: String(localized: "Monochrome", comment: "Theme name: solid black")
        case .frosted: String(localized: "Frosted", comment: "Theme name: blurred, see-through")
        case .liquidGlass: String(localized: "Liquid Glass", comment: "Theme name: Apple's glass material")
        }
    }

    var help: String {
        switch self {
        case .monochrome: String(localized: "Solid black. The default.")
        case .frosted: String(localized: "Matte black fading into a soft blur of what's behind.")
        case .liquidGlass where NotchTheme.supportsLiquidGlass: String(localized: "See-through glass that bends what's behind it.")
        case .liquidGlass: String(localized: "Needs macOS 26 or later. Shows as Frosted on this Mac.")
        }
    }
}
