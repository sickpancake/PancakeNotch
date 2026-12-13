import Foundation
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

    @Test func liquidGlassFallsBackToFrostedOnOlderMacs() {
        #expect(NotchTheme.liquidGlass.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: false) == .frosted)
        #expect(NotchTheme.liquidGlass.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: true) == .liquidGlass)
        #expect(NotchTheme.frosted.resolved(reduceTransparency: false, increaseContrast: false, supportsLiquidGlass: false) == .frosted)
    }
}
