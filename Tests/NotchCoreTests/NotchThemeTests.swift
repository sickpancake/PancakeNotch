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

    @Test func glassTransparencyIsSavedAndKeptInRange() {
        let defaults = freshDefaults()
        #expect(ThemeSettings(defaults: defaults).glassShade == 1)
        ThemeSettings(defaults: defaults).glassTransparency = 80
        #expect(ThemeSettings(defaults: defaults).glassTransparency == 80)
        defaults.set(400.0, forKey: ThemeSettings.glassTransparencyKey)
        #expect(ThemeSettings(defaults: defaults).glassShade == 0)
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
        .environment(\.surfaceTheme, theme)
        // The card sits low in a tall panel, where the backdrop is palest.
        .frame(height: 240, alignment: .bottom)
        .background(ThemeBackdrop(theme: theme, cutout: CGSize(width: 0, height: 10), isSnapshot: true))
        .background(.white)
        let renderer = ImageRenderer(content: sample)
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        // Sampled by fraction of the picture, so its pixel size doesn't matter.
        func luminance(_ fraction: Double) throws -> CGFloat {
            let x = Int(Double(image.pixelsWide) * fraction), y = image.pixelsHigh * 7 / 8
            // The pixels are already sRGB, but labeled "Generic RGB": converting them would brighten every grey.
            let color = try #require(image.colorAt(x: x, y: y))
            return pow((color.redComponent + 0.055) / 1.055, 2.4)
        }
        let ratio = try (luminance(0.25) + 0.05) / (luminance(0.75) + 0.05)
        // See-through themes trade some of the muted labels' contrast for the desktop's colors (main text stays
        // above 4.5:1); Increase Contrast turns them solid.
        #expect(ratio >= (theme == .frosted ? 3.4 : 3))
    }

    /// A module's own card (white at 6%) with a muted label (white at 55%), as Timer and Shelf draw them.
    @Test(arguments: [NotchTheme.frosted, .liquidGlass])
    func mutedModuleLabelsOverWhiteWindows(_ theme: NotchTheme) throws {
        let sample = HStack(spacing: 0) { Color.white.opacity(0.55); Color.clear }
            .frame(width: 100, height: 60)
            .background(.white.opacity(0.06))
            .background(ThemeBackdrop(theme: theme, cutout: CGSize(width: 0, height: 10), isSnapshot: true, shadesPage: true))
            .background(.white)
        let renderer = ImageRenderer(content: sample)
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        func luminance(_ fraction: Double) throws -> CGFloat {
            let x = Int(Double(image.pixelsWide) * fraction), y = image.pixelsHigh * 9 / 10
            // The pixels are already sRGB, but labeled "Generic RGB": converting them would brighten every grey.
            let color = try #require(image.colorAt(x: x, y: y))
            return pow((color.redComponent + 0.055) / 1.055, 2.4)
        }
        let ratio = try (luminance(0.25) + 0.05) / (luminance(0.75) + 0.05)
        // See-through themes trade some of the muted labels' contrast for the desktop's colors (main text stays
        // above 4.5:1); Increase Contrast turns them solid.
        #expect(ratio >= (theme == .frosted ? 3.4 : 3))
    }

    /// The glass takes in the desktop by itself; a blur under it would only cover that up again.
    @Test(.enabled(if: NotchTheme.supportsLiquidGlass)) func nothingSitsUnderTheGlass() {
        let host = NSHostingView(rootView: ThemeBackdrop(theme: .liquidGlass, cutout: CGSize(width: 0, height: 10)).frame(width: 200, height: 100))
        host.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        host.layoutSubtreeIfNeeded()
        var glass = 0, blurs = 0
        func visit(_ view: NSView) {
            if view.className == "NSGlassEffectView" { glass += 1; return } // its own insides don't count
            if view is NSVisualEffectView { blurs += 1 }
            view.subviews.forEach(visit)
        }
        visit(host)
        #expect(glass == 1)
        #expect(blurs == 0)
    }

    /// The shadow is drawn around the panel only: inside, it would darken the see-through surface.
    @Test func outlineShadowLeavesThePanelClear() throws {
        let shape = NotchShape(topRadius: 0, bottomRadius: 10)
        let renderer = ImageRenderer(content: OutlineShadow(shape: shape).frame(width: 100, height: 60).padding(30))
        renderer.scale = 1
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        #expect(try #require(image.colorAt(x: 80, y: 60)).alphaComponent < 0.01) // the panel's middle
        #expect(try #require(image.colorAt(x: 80, y: 95)).alphaComponent > 0.1) // 5 pt below it
    }

    @Test func liquidGlassFallsBackToFrostedOnOlderMacs() {
        #expect(NotchTheme.liquidGlass.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: false) == .frosted)
        #expect(NotchTheme.liquidGlass.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: true) == .liquidGlass)
        #expect(NotchTheme.frosted.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: false) == .frosted)
    }
}
