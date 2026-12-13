import AppKit
import SwiftUI
import Testing
@testable import NotchCore

@MainActor
struct NotchThemeTests {
    private func freshDefaults() -> UserDefaults {
        let name = "NotchThemeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultsToMonochrome() {
        #expect(ThemeSettings(defaults: freshDefaults()).theme == .monochrome)
    }

    @Test func savesAndLoadsTheChosenTheme() {
        let defaults = freshDefaults()
        ThemeSettings(defaults: defaults).theme = .frosted
        #expect(ThemeSettings(defaults: defaults).theme == .frosted)
    }

    @Test func unknownSavedThemeReadsAsMonochrome() {
        let defaults = freshDefaults()
        defaults.set("neon", forKey: ThemeSettings.key)
        #expect(ThemeSettings(defaults: defaults).theme == .monochrome)
    }

    @Test func accessibilitySettingsTurnEveryThemeSolid() {
        for theme in NotchTheme.allCases {
            #expect(theme.resolved(reduceTransparency: true, increaseContrast: false, supportsLiquidGlass: true) == .monochrome)
            #expect(theme.resolved(reduceTransparency: false, increaseContrast: true, supportsLiquidGlass: true) == .monochrome)
        }
    }

    @Test(arguments: [NotchTheme.frosted, .liquidGlass])
    func mutedHomeLabelsOverWhiteWindows(_ theme: NotchTheme) throws {
        let sample = HomeWidgetCard(kind: .nowPlaying, size: CGSize(width: 100, height: 60), opens: false) {
            // Half-opacity white like HomeWidgetEmptyLine, beside the bare card.
            HStack(spacing: 0) { Color.white.opacity(0.5); Color.clear }
        } open: {}
        .environment(\.hasTranslucentBackdrop, true)
        .background(ThemeBackdrop(theme: theme, isSnapshot: true))
        .background(.white)
        let renderer = ImageRenderer(content: sample)
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        // Sampled by fraction of the picture, so its pixel size doesn't matter.
        func luminance(_ fraction: Double) throws -> CGFloat {
            let x = Int(Double(image.pixelsWide) * fraction), y = image.pixelsHigh / 2
            let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            return pow((color.redComponent + 0.055) / 1.055, 2.4)
        }
        let ratio = try (luminance(0.25) + 0.05) / (luminance(0.75) + 0.05)
        #expect(ratio >= 4.5)
    }

    @Test func liquidGlassFallsBackToFrostedOnOlderMacs() {
        #expect(NotchTheme.liquidGlass.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: false) == .frosted)
        #expect(NotchTheme.liquidGlass.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: true) == .liquidGlass)
        #expect(NotchTheme.frosted.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: false) == .frosted)
    }
}
