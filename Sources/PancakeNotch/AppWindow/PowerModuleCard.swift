import PowerCore
import SwiftUI

/// Power on the Modules page: a practice notch at 76%, what it does with its switch, and when the
/// charge sits beside the notch.
struct PowerModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void

    private let points = [
        String(localized: "Shows the charge beside the notch when you want it there"),
        String(localized: "A bolt while charging; desktops with no battery stay out of the way"),
        String(localized: "The open page has the ring, time estimate, condition and Low Power Mode"),
        String(localized: "Home's Battery widget opens it"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "power",
            practice: .power,
            summary: String(localized: "Keep the Mac's battery in sight: as much or as little of it as you want beside the notch, with the details one click away."),
            points: points,
            inactiveHint: String(localized: "Turn on Power to try it here."),
            activeHint: String(localized: "A practice battery: it doesn't read your Mac. Hover the notch and open Power."),
            learnHint: String(localized: "Opens a hands-on Power lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            PowerSettingsRows(settings: context.powerSettings)
        }
    }
}

/// Power's settings, as rows with hairlines between them.
struct PowerSettingsRows: View {
    @Bindable var settings: PowerSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HairlineRows {
            SettingsRow(
                title: String(localized: "Beside the notch"),
                subtitle: String(localized: "When the charge shows in a compact ear. Never keeps Power openable from the Library and Home without taking a spot beside the notch.")
            ) {
                MonochromeSegmented(
                    title: String(localized: "Beside the notch"),
                    options: [
                        (PowerEarVisibility.always, String(localized: "Always")),
                        (.onBattery, String(localized: "On battery")),
                        (.belowPercent, String(localized: "Below")),
                        (.never, String(localized: "Never")),
                    ],
                    selection: $settings.earVisibility
                )
            }
            .searchTarget("power.ear")
            if settings.earVisibility == .belowPercent {
                SettingsRow(
                    title: String(localized: "Show below"),
                    subtitle: String(localized: "The charge appears at or below this level, whether the Mac is on battery or plugged in.")
                ) {
                    MonochromeSegmented(
                        title: String(localized: "Show below"),
                        options: PowerSettings.percentChoices.map { ($0, "\($0)%") },
                        selection: $settings.earBelowPercent
                    )
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.25), value: settings.earVisibility)
    }
}
