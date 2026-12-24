import CalendarCore
import SwiftUI

/// The preview stays a practice copy, even when the real notch is connected.
struct CalendarModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void
    @State private var resetRequest = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var center: CalendarCenter { context.calendar }

    private var connectTitle: String {
        if center.needsSettings { return String(localized: "Open System Settings") }
        return String(localized: "Connect Apple Calendar")
    }

    private var summary: String {
        if center.isConnected { return String(localized: "Connected to Apple Calendar. Choose which calendars appear in the notch under Settings.") }
        if center.needsSettings { return String(localized: "Allow Full Access for PancakeNotch in System Settings → Privacy & Security → Calendars.") }
        return center.accessError ?? String(localized: "Connect Apple Calendar to see today's events in the notch. macOS asks for Full Access so you can see and add events.")
    }

    private func connect() {
        Task { await center.connect() }
    }

    private var primaryAction: (title: String, run: () -> Void)? {
        if center.isConnected { return (String(localized: "Add Event"), { showsSettings = true }) }
        if center.requesting { return nil }
        return (connectTitle, connect)
    }

    private let points = [
        String(localized: "A ring beside the notch counts down the last ten minutes before a meeting"),
        String(localized: "A heads-up under the notch one minute before"),
        String(localized: "Join Zoom, Meet, Teams, FaceTime and Webex calls from the notch"),
        String(localized: "What's left today side by side, and Next Event and Agenda widgets for Home"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "calendar",
            practice: .calendar,
            resetExampleRequest: resetRequest,
            primaryAction: primaryAction,
            summary: summary,
            points: points,
            inactiveHint: String(localized: "Turn on Calendar to connect your Mac's calendars or try a sample day."),
            activeHint: String(localized: "This preview uses sample events. Hover here to try Join without opening a call."),
            learnHint: String(localized: "Opens a hands-on Calendar lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            HairlineRows {
                if center.isConnected {
                    CalendarEventForm(center: center, settings: context.calendarSettings)
                        .searchTarget("calendar.connect")
                    ForEach(center.calendars) { calendar in
                        SettingsRow(title: calendar.name) {
                            Toggle(calendar.name, isOn: Binding(
                                get: { !context.calendarSettings.hiddenIDs.contains(calendar.id) },
                                set: { visible in
                                    if visible { context.calendarSettings.hiddenIDs.remove(calendar.id) }
                                    else { context.calendarSettings.hiddenIDs.insert(calendar.id) }
                                    center.reload()
                                }
                            ))
                            .labelsHidden()
                            .accessibilityHint(Text("Show events from this calendar in the notch."))
                        }
                    }
                } else {
                    SettingsRow(title: String(localized: "Apple Calendar"), subtitle: summary) {
                        Button(connectTitle, action: connect).disabled(center.requesting)
                    }
                    .searchTarget("calendar.connect")
                }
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
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: center.isConnected)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: summary)
    }
}

private struct CalendarEventForm: View {
    let center: CalendarCenter
    let settings: CalendarSettings
    @State private var title = ""
    @State private var address = ""
    @State private var start: Date
    @State private var end: Date
    @State private var selectedID: String?
    @State private var saving = false
    @State private var result: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(center: CalendarCenter, settings: CalendarSettings) {
        self.center = center
        self.settings = settings
        let now = center.now
        let start = (Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now) + 600
        _start = State(initialValue: start)
        _end = State(initialValue: start + 1800)
    }

    var body: some View {
        let choices = center.calendars.filter(\.writable)
        if let first = choices.first {
            let id = selectedID ?? choices.first { !settings.hiddenIDs.contains($0.id) }?.id ?? first.id
            let url = address.trimmingCharacters(in: .whitespacesAndNewlines)
            let link = url.isEmpty ? nil : MeetingLink.find(in: [url])
            let problem = validation(id: id, url: url, link: link)
            VStack(alignment: .leading, spacing: 10) {
                SettingsRowLabel(title: String(localized: "Add event"), subtitle: String(localized: "Save to Apple Calendar. The notch shows only today's remaining events from calendars switched on below."))
                HStack {
                    field(String(localized: "Event title"), text: $title)
                    MonochromeDropdown(title: String(localized: "Save to calendar"),
                                       sections: [choices.map { DropdownOption(value: $0.id, label: $0.name) }],
                                       selection: Binding(get: { id }, set: { selectedID = $0 }), width: 220)
                }
                HStack {
                    DatePicker("Starts", selection: $start)
                        .onChange(of: start) { old, new in end = new + max(60, end.timeIntervalSince(old)) }
                    Spacer()
                    DatePicker("Ends", selection: $end)
                }
                .datePickerStyle(.field)
                .font(.app(size: 12.5))
                field(String(localized: "Meeting link (optional)"), text: $address)
                HStack {
                    if let message = problem ?? result {
                        Text(message)
                            .font(.app(size: 12.5, weight: .medium))
                            .contentTransition(.opacity)
                    }
                    Spacer()
                    Button(String(localized: "Save Event")) {
                        saving = true
                        result = nil
                        Task {
                            defer { saving = false }
                            do {
                                try await center.add(title: title, start: start, end: end, link: link, calendarID: id)
                                title = ""
                                address = ""
                                result = String(localized: "Saved to Apple Calendar.")
                            } catch {
                                result = String(localized: "Couldn't save the event. Check calendar access and try again.")
                            }
                        }
                    }
                    .buttonStyle(ProminentPillButtonStyle())
                    .disabled(problem != nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .disabled(saving)
            .onChange(of: title) { if !title.isEmpty { result = nil } }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: problem ?? result)
            .settingsRowPadding()
        } else {
            SettingsRowLabel(title: String(localized: "Add event"), subtitle: String(localized: "No writable calendar. Create a calendar in Apple Calendar or add an account there to save events."))
                .settingsRowPadding()
        }
    }

    private func validation(id: String, url: String, link: MeetingLink?) -> String? {
        if !center.calendars.contains(where: { $0.id == id && $0.writable }) { return String(localized: "Choose a writable calendar.") }
        if end <= start { return String(localized: "The end must be after the start.") }
        if !url.isEmpty && link?.url.absoluteString != url { return String(localized: "Use a Zoom, Meet, Teams, FaceTime or Webex HTTPS link.") }
        return nil
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .accessibilityLabel(Text(label))
            .textFieldStyle(.plain)
            .font(.app(size: 13.5, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(AppPalette.hover, in: .rect(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AppPalette.hairlineStrong))
    }
}
