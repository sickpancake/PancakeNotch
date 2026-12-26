import CalendarCore
import SwiftUI

/// The preview stays a practice copy, even when the real notch is connected.
struct CalendarModuleCard: View {
    let context: AppContext
    @Binding var showsSettings: Bool
    let learn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var center: CalendarCenter { context.calendar }

    private var connectTitle: String {
        if center.needsSettings { return String(localized: "Open System Settings") }
        return String(localized: "Connect Apple Calendar")
    }

    private var summary: String {
        if center.isConnected { return String(localized: "Connected to Apple Calendar.") }
        if center.needsSettings { return String(localized: "Allow Full Access for PancakeNotch in System Settings → Privacy & Security → Calendars.") }
        return center.accessError ?? String(localized: "See today or the next seven days in the notch. Your Mac asks for Full Access so you can see and add events.")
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
        String(localized: "Switch between Up Next, Timeline and Week"),
        String(localized: "Counts down the last 10 minutes to a meeting"),
        String(localized: "Joins video calls in one click"),
    ]

    var body: some View {
        ModuleCard(
            context: context,
            moduleID: "calendar",
            practice: .calendar,
            primaryAction: primaryAction,
            summary: summary,
            points: points,
            inactiveHint: String(localized: "Turn on Calendar to connect your Mac's calendars or try a sample day."),
            activeHint: String(localized: "Sample events. Hover the notch to try it."),
            learnHint: String(localized: "Opens a hands-on Calendar lesson on the Learn page."),
            showsSettings: $showsSettings,
            learn: learn
        ) {
            HairlineRows {
                if center.isConnected {
                    CalendarEventForm(center: center, settings: context.calendarSettings)
                        .searchTarget("calendar.connect")
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsRowLabel(title: String(localized: "Calendars in the notch"))
                        ForEach(center.calendars) { calendar in
                            HStack(spacing: 24) {
                                Text(calendar.name)
                                    .font(.app(size: 13.5))
                                    .foregroundStyle(AppPalette.secondaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityHidden(true)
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
                    }
                    .settingsRowPadding()
                } else {
                    SettingsRow(title: String(localized: "Apple Calendar"), subtitle: summary) {
                        Button(connectTitle, action: connect).disabled(center.requesting)
                    }
                    .searchTarget("calendar.connect")
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: center.isConnected)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: summary)
    }
}

/// Title, start, length: the rest of an event is Apple Calendar's job.
struct CalendarEventForm: View {
    let center: CalendarCenter
    let settings: CalendarSettings
    @State private var title = ""
    @State private var start: Date
    @State private var minutes = 30
    @State private var selectedID: String?
    @State private var saving = false
    @State private var result: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(center: CalendarCenter, settings: CalendarSettings) {
        self.center = center
        self.settings = settings
        _start = State(initialValue: Self.defaultStart(now: center.now))
    }

    static func defaultStart(now: Date, calendar: Calendar = .current) -> Date {
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        guard let today = calendar.dateInterval(of: .day, for: now) else { return minute }
        return min(minute + 600, today.end - 60)
    }

    var body: some View {
        let choices = center.calendars.filter(\.writable)
        if !choices.isEmpty {
            let id = Self.target(selected: selectedID, choices: choices, hidden: settings.hiddenIDs)
            VStack(alignment: .leading, spacing: 10) {
                SettingsRowLabel(title: String(localized: "Add event"))
                HStack(spacing: 10) {
                    titleField
                    if choices.count > 1 || id == nil {
                        MonochromeDropdown(title: String(localized: "Save to calendar"),
                                           sections: [choices.map { DropdownOption(value: String?.some($0.id), label: $0.name) }],
                                           selection: Binding(get: { id }, set: { selectedID = $0 }), width: 200)
                    }
                }
                HStack(spacing: 10) {
                    StartField(date: $start)
                        .fixedSize()
                        // The system draws its text high and inset: line it up with the other fields.
                        .padding(EdgeInsets(top: 3, leading: -3, bottom: 0, trailing: -3))
                        .modifier(FieldBox())
                    MonochromeDropdown(title: String(localized: "Length"),
                                       sections: [[15, 30, 45, 60, 90, 120].map { DropdownOption(value: $0, label: Self.length($0)) }],
                                       selection: $minutes, width: 120)
                    Spacer(minLength: 0)
                    Button(String(localized: "Save")) { if let id { save(to: id) } }
                        .buttonStyle(ProminentPillButtonStyle())
                        .accessibilityLabel(Text("Save Event"))
                        .disabled(id == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let result = id == nil ? String(localized: "That calendar is no longer available. Choose another one.") : result {
                    Text(result)
                        .font(.app(size: 12.5, weight: .medium))
                        .contentTransition(.opacity)
                        .transition(.opacity)
                }
            }
            .disabled(saving)
            .onAppear { if title.isEmpty { start = Self.defaultStart(now: center.now) } }
            .onChange(of: title) {
                guard !title.isEmpty else { return }
                result = nil
                if selectedID == nil { selectedID = id }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: result)
            .settingsRowPadding()
        } else {
            SettingsRowLabel(title: String(localized: "Add event"), subtitle: String(localized: "Your calendars are read-only. Create one in Apple Calendar to add events."))
                .settingsRowPadding()
        }
    }

    /// Once a draft has a calendar, only the person moves it: if that one goes away there's no target until they choose.
    static func target(selected: String?, choices: [CalendarChoice], hidden: Set<String>) -> String? {
        guard let selected else { return (choices.first { !hidden.contains($0.id) } ?? choices.first)?.id }
        return choices.contains { $0.id == selected } ? selected : nil
    }

    private func save(to id: String) {
        saving = true
        result = nil
        Task {
            defer { saving = false }
            do {
                try await center.add(title: title, start: start, end: start + Double(minutes) * 60, calendarID: id)
                title = ""
                result = String(localized: "Saved to Apple Calendar.")
            } catch {
                result = String(localized: "Couldn't save the event. Check calendar access and try again.")
            }
        }
    }

    /// "30 min", "1 hr, 30 min".
    private static func length(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private var titleField: some View {
        TextField(String(localized: "Event title"), text: $title)
            .textFieldStyle(.plain)
            .font(.app(size: 13.5, weight: .medium))
            .modifier(FieldBox())
    }
}

/// The box around the form's title and start.
private struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(AppPalette.hover, in: .rect(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AppPalette.hairlineStrong))
    }
}

/// The system's date and time field without its own box, which SwiftUI's `DatePicker` can't drop.
/// Clicking the date shows a month to pick from.
private struct StartField: NSViewRepresentable {
    @Binding var date: Date
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textField
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.presentsCalendarOverlay = true
        picker.isBordered = false
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.font = .systemFont(ofSize: 13.5, weight: .medium)
        picker.setAccessibilityLabel(String(localized: "Starts"))
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        if picker.dateValue != date { picker.dateValue = date }
        picker.isEnabled = isEnabled
    }

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    @MainActor
    final class Coordinator: NSObject {
        var date: Binding<Date>
        init(date: Binding<Date>) { self.date = date }
        @objc func changed(_ picker: NSDatePicker) { date.wrappedValue = picker.dateValue }
    }
}
