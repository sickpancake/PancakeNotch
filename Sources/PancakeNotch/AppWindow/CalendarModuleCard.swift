import SwiftUI

/// Calendar on the Modules page: a practice notch with made-up events, and what it does with its switch.
struct CalendarModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void
    @State private var resetRequest = 0

    private let points = [
        String(localized: "A ring beside the notch counts down the last ten minutes before a meeting"),
        String(localized: "A heads-up under the notch one minute before"),
        String(localized: "Try Join without opening a call or leaving the notch"),
        String(localized: "What's left today side by side, and Next Event and Agenda widgets for Home"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "calendar",
            practice: .calendar,
            resetExampleRequest: resetRequest,
            summary: String(localized: "Try a day of sample events here or in Learn. Calendar doesn't read your Mac's calendars or open calls."),
            points: points,
            inactiveHint: String(localized: "Turn on Calendar to try it here."),
            activeHint: String(localized: "A practice day with made-up events: your calendars aren't read. Hover the notch and join Design sync."),
            learnHint: String(localized: "Opens a hands-on Calendar lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            HairlineRows {
                SettingsRow(
                    title: String(localized: "Practice day"),
                    subtitle: String(localized: "Start again with Design sync in two minutes. Your calendars stay untouched.")
                ) {
                    Button(String(localized: "Restart")) {
                        resetRequest += 1
                        showsSettings = false
                    }
                    .accessibilityLabel(Text("Restart practice day"))
                }
                .searchTarget("calendar.practice")
            }
        }
    }
}
