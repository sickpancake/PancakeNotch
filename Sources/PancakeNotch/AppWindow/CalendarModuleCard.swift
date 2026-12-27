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
        if center.isConnected { return (String(localized: "Add Event"), { context.navigation.showsCalendarEventForm = true }) }
        if center.requesting { return nil }
        return (connectTitle, connect)
    }

    private let points = [
        String(localized: "Switch between Up Next, Timeline and Week"),
        String(localized: "Counts down the last 10 minutes to a meeting"),
        String(localized: "Joins video calls in one click"),
    ]

    var body: some View {
        @Bindable var navigation = context.navigation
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
            Group {
                if center.isConnected {
                    CalendarVisibility(center: center, settings: context.calendarSettings)
                } else {
                    connection.searchTarget("calendar.connect")
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: center.isConnected)
        }
        .sheet(isPresented: $navigation.showsCalendarEventForm) {
            Group {
                if center.isConnected {
                    CalendarEventForm(center: center, settings: context.calendarSettings)
                } else {
                    ModuleSettingsSheet(title: String(localized: "Calendar"), symbol: "calendar",
                                        close: { navigation.showsCalendarEventForm = false }) {
                        connection
                    }
                }
            }
            .searchTarget("calendar.add")
            .environment(navigation)
        }
        .onDisappear { navigation.showsCalendarEventForm = false }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: summary)
    }

    private var connection: some View {
        SettingsRow(title: String(localized: "Apple Calendar"), subtitle: summary) {
            Button(connectTitle, action: connect).disabled(center.requesting)
        }
    }
}

struct CalendarVisibility: View {
    let center: CalendarCenter
    let settings: CalendarSettings

    var body: some View {
        let calendars = center.calendars
        let shown = calendars.count { !settings.hiddenIDs.contains($0.id) }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(String(localized: "Calendars in the notch"))
                        .foregroundStyle(AppPalette.primaryText)
                        .font(.app(size: 15, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !calendars.isEmpty {
                        Text(String(localized: "\(shown) of \(calendars.count) shown"))
                            .monospacedDigit()
                    }
                }
                Text(calendars.isEmpty
                     ? String(localized: "No calendars found. Add a calendar in Apple Calendar to see its events here.")
                     : String(localized: "These switches only affect events and reminders in the notch."))
            }
            .searchTarget("calendar.connect", inset: -6)
            if !calendars.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 0) {
                    GridRow {
                        Text(String(localized: "Calendar"))
                        Text(String(localized: "Account"))
                        Text(String(localized: "Show"))
                            .gridColumnAlignment(.center)
                    }
                    .font(.app(size: 12, weight: .semibold))
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
                    ForEach(calendars) { calendar in
                        AppPalette.hairline.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            Text(calendar.title)
                                .font(.app(size: 13.5, weight: .medium))
                                .foregroundStyle(AppPalette.primaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityHidden(true)
                            Text(calendar.account ?? "—")
                                .frame(width: 170, alignment: .leading)
                                .accessibilityHidden(true)
                            Toggle(calendar.name, isOn: Binding(
                                get: { !settings.hiddenIDs.contains(calendar.id) },
                                set: { visible in
                                    if visible { settings.hiddenIDs.remove(calendar.id) }
                                    else { settings.hiddenIDs.insert(calendar.id) }
                                    center.reload()
                                }
                            ))
                            .labelsHidden()
                            .accessibilityHint(Text("Show events from this calendar in the notch."))
                        }
                        .padding(.vertical, 9)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(calendar.name)
                    }
                }
            }
        }
        .font(.app(size: 12.5))
        .foregroundStyle(AppPalette.secondaryText)
        .settingsRowPadding()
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
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss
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
        let id = Self.target(selected: selectedID, choices: choices, hidden: settings.hiddenIDs)
        VStack(alignment: .leading, spacing: 18) {
            Label(String(localized: "Add event"), systemImage: "calendar.badge.plus")
                .font(.app(size: 18, weight: .bold))
                .foregroundStyle(AppPalette.primaryText)
                .frame(minHeight: 26)
                .accessibilityAddTraits(.isHeader)

            if choices.isEmpty {
                Text(center.calendars.isEmpty
                     ? String(localized: "Create a calendar in Apple Calendar before adding an event.")
                     : String(localized: "Your calendars are read-only. Create a calendar in Apple Calendar to add events."))
            } else {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow {
                        // 60 + 16 + 360 fills the sheet, so the fields end where the buttons do.
                        Text(String(localized: "Title")).frame(width: 60, alignment: .leading)
                        titleField.frame(width: 360)
                    }
                    GridRow {
                        Text(String(localized: "Starts"))
                        StartField(date: $start)
                            .fixedSize()
                            .padding(EdgeInsets(top: 3, leading: -3, bottom: 0, trailing: -3))
                            .modifier(FieldBox())
                    }
                    GridRow {
                        Text(String(localized: "Duration"))
                        MonochromeDropdown(title: String(localized: "Duration"),
                                           sections: [[15, 30, 45, 60, 90, 120].map { DropdownOption(value: $0, label: Self.length($0)) }],
                                           selection: $minutes, width: 152)
                    }
                    GridRow {
                        Text(String(localized: "Calendar"))
                        if choices.count > 1 || id == nil {
                            MonochromeDropdown(title: String(localized: "Choose a calendar"),
                                               sections: [choices.map { DropdownOption(value: String?.some($0.id), label: $0.name) }],
                                               selection: Binding(get: { id }, set: { selectedID = $0 }), width: 360)
                        } else {
                            Text(choices[0].name)
                                .foregroundStyle(AppPalette.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.app(size: 13.5, weight: .medium))
                if let message = message(for: id) {
                    Text(message)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 10) {
                Spacer()
                Button(choices.isEmpty ? String(localized: "Done") : String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !choices.isEmpty {
                    Button(String(localized: "Save event")) { if let id { save(to: id) } }
                        .buttonStyle(ProminentPillButtonStyle())
                        .disabled(id == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .font(.app(size: 12.5))
        .foregroundStyle(AppPalette.secondaryText)
        .padding(AppMetrics.cardInset)
        .frame(width: 476)
        .background(AppPalette.background)
        .appControlStyle()
        .followsMotionSettings()
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .onChange(of: title) {
            guard !title.isEmpty else { return }
            saveError = nil
            if selectedID == nil { selectedID = id }
        }
        .onChange(of: selectedID) { saveError = nil }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: saveError)
    }

    private func message(for id: String?) -> String? {
        guard let id else { return String(localized: "That calendar is no longer available. Choose another one.") }
        if let saveError { return saveError }
        if settings.hiddenIDs.contains(id) {
            return String(localized: "This calendar is hidden, so the event won’t appear in the notch.")
        }
        return nil
    }

    /// Once a draft has a calendar, only the person moves it: if that one goes away there's no target until they choose.
    static func target(selected: String?, choices: [CalendarChoice], hidden: Set<String>) -> String? {
        guard let selected else { return (choices.first { !hidden.contains($0.id) } ?? choices.first)?.id }
        return choices.contains { $0.id == selected } ? selected : nil
    }

    private func save(to id: String) {
        saving = true
        saveError = nil
        Task {
            defer { saving = false }
            do {
                try await center.add(title: title, start: start, end: start + Double(minutes) * 60, calendarID: id)
                dismiss()
            } catch {
                saveError = String(localized: "Couldn't save the event. Check calendar access and try again.")
            }
        }
    }

    /// "30 min", "1 hr, 30 min".
    private static func length(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private var titleField: some View {
        TextField(String(localized: "Event title"), text: $title,
                  prompt: Text(String(localized: "e.g. Team meeting")).foregroundStyle(AppPalette.tertiaryText))
            .textFieldStyle(.plain)
            .foregroundStyle(AppPalette.primaryText)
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
