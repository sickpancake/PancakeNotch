import SwiftUI

/// Calendar on the Modules page: a practice notch with made-up events, and what it does with its switch.
/// It has no settings yet: choosing calendars comes with reading them (issue #61).
struct CalendarModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void

    private let points = [
        String(localized: "A ring beside the notch counts down the last ten minutes before a meeting"),
        String(localized: "A heads-up under the notch one minute before"),
        String(localized: "Join a Zoom, Meet, Teams, FaceTime or Webex call in one click"),
        String(localized: "What's left today side by side, and Next Event and Agenda widgets for Home"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "calendar",
            practice: .calendar,
            summary: String(localized: "Never miss the start of a meeting. For now it runs on a practice day: reading your Mac's calendars comes in a later update."),
            points: points,
            inactiveHint: String(localized: "Turn on Calendar to try it here."),
            activeHint: String(localized: "A practice day with made-up events: your calendars aren't read. Hover the notch and join Design sync."),
            learnHint: String(localized: "Opens a hands-on Calendar lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            HairlineRows {
                SettingsRow(
                    title: String(localized: "Calendars"),
                    subtitle: String(localized: "Choosing which calendars show comes with reading them, in a later update.")
                ) {
                    EmptyView()
                }
                .searchTarget("calendar.calendars")
            }
        }
    }
}
