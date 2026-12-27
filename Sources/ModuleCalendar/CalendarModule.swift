import AppKit
import CalendarCore
import NotchCore
import Observation
import SwiftUI

extension CalendarPage {
    var next: Self {
        switch self {
        case .upNext: .timeline
        case .timeline: .week
        case .week: .upNext
        }
    }

    var symbol: String {
        switch self {
        case .upNext: "list.bullet.rectangle"
        case .timeline: "chart.bar.fill"
        case .week: "square.grid.3x2.fill"
        }
    }

    var switchLabel: String {
        switch next {
        case .upNext: String(localized: "Switch to Up Next")
        case .timeline: String(localized: "Switch to Timeline")
        case .week: String(localized: "Switch to Week")
        }
    }
}

/// Calendar in the notch (issue #61): from ten minutes before the next event a countdown ring sits beside
/// the notch, a strip says so a minute before, and a call that started without you waits there until you
/// join or dismiss it. Its page shows the next event with Join, and what's left today.
@MainActor
@Observable
public final class CalendarModule: NotchModule {
    public let center: CalendarCenter
    private(set) var page: CalendarPage
    var selectedDay: Date?
    private var selectedID: String?
    var selectedEvent: CalendarEvent? { selectedID.flatMap { center.event(id: $0) } }
    private(set) var details: CalendarDetails?
    private(set) var loadingDetails: Task<Void, Never>?
    @ObservationIgnored private var detailRevision = 0
    private let settings: CalendarSettings?

    @ObservationIgnored public private(set) weak var notch: NotchViewModel?
    /// Rendering off-screen: plain rings.
    @ObservationIgnored public var isSnapshot = false
    /// Whether this copy shows the strip. Home's live copy shares the center but stays quiet.
    @ObservationIgnored private let presents: Bool
    @ObservationIgnored private var observationGeneration = 0
    /// What the last strip was for, so each moment is told once.
    @ObservationIgnored private var told: CalendarPhase = .idle
    /// It became due while the notch was open: the strip shows once it closes.
    @ObservationIgnored private var stripPending = false
    /// How long the strip stays under the notch.
    @ObservationIgnored var stripTime: Duration = .seconds(6)

    public init(center: CalendarCenter, settings: CalendarSettings? = nil, presents: Bool = true) {
        self.center = center
        self.settings = settings
        page = settings?.page ?? .upNext
        self.presents = presents
    }

    // MARK: NotchModule

    public var moduleID: String { "calendar" }
    public var title: String { String(localized: "Calendar", comment: "Module name") }
    public var symbol: String { "calendar" }
    public var menuStatus: String? { CalendarText.status(center) }

    /// An ear from ten minutes before an event, and while a started call waits.
    public var isActive: Bool { center.phase != .idle }
    public var waitsForYou: Bool { if case .waiting = center.phase { true } else { false } }
    public var wantsFocus: Bool { waitsForYou }
    public var accessibilityStatus: String? { CalendarText.status(center) }

    public func attach(to notch: NotchViewModel?) {
        observationGeneration += 1
        self.notch = notch
        guard notch != nil else { notchDidClose(); return }
        observe()
        notch?.activityChanged()
        tell()
    }

    public func expandedView(layout: NotchLayout) -> AnyView {
        AnyView(CalendarView(module: self, layout: CalendarLayout(layout)))
    }

    /// The ring and the minutes; ranked like any other module, and first once a call waits (`waitsForYou`).
    public var earConfiguration: CompactEarConfiguration? { CompactEarConfiguration() }

    public func compactEars(layout: NotchLayout) -> CompactEars? {
        CompactEars(main: AnyView(CalendarEar(module: self, width: layout.compactEarContentWidth, height: layout.geometry.compactHeight)))
    }

    public func peekView(layout: NotchLayout) -> AnyView? {
        CalendarText.strip(center.phase).map { AnyView(CalendarPeek(text: $0, waits: waitsForYou)) }
    }

    public var peekSummary: String? {
        CalendarText.strip(center.phase).map { $0.title + " · " + $0.detail }
    }

    public func notchDidOpen() {
        // macOS may not say when calendar access changed: look again when the page shows.
        if page == .week { center.showWeek(for: self) } else { center.reload() }
        // The page shows it: nothing left to tell.
        if notch?.selectedModule === self { stripPending = false }
    }

    public func notchDidClose() {
        select(nil)
        if page == .week { center.hideWeek(for: self) }
        selectedDay = nil
    }

    public func handleKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, selectedEvent != nil else { return false }
        back()
        return true
    }

    // MARK: Following the center

    /// Re-checks the ear whenever the next event's phase changes. Observation only.
    private func observe() {
        let generation = observationGeneration
        withObservationTracking {
            _ = center.phase
            _ = center.eventsRevision
            _ = notch?.state
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.notch != nil, self.observationGeneration == generation else { return }
                if self.selectedID != nil, self.detailRevision != self.center.eventsRevision {
                    self.select(self.selectedEvent)
                }
                self.notch?.activityChanged()
                self.tell()
                self.observe()
            }
        }
    }

    /// A minute before, and again when it starts without you: a strip where it can be seen, and a word to
    /// VoiceOver. Open on this page: the page shows it. Open elsewhere: the strip when the notch closes.
    private func tell() {
        guard presents, let notch else { return }
        let phase = center.phase
        guard let text = CalendarText.strip(phase) else {
            if told != .idle { notch.endPeek(of: self) }
            told = .idle
            stripPending = false
            return
        }
        if phase != told {
            told = phase
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: text.spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
            stripPending = true
        }
        guard stripPending else { return }
        if notch.state == .expanded {
            if notch.selectedModule === self, notch.showsModule { stripPending = false }
        } else {
            stripPending = false
            notch.requestPeek(from: self, for: stripTime, revealsInFullScreen: false)
        }
    }

    // MARK: Actions

    func show(_ page: CalendarPage) {
        user {
            select(nil)
            if self.page == .week { center.hideWeek(for: self) }
            self.page = page
            settings?.page = page
            selectedDay = nil
            if page == .week { center.showWeek(for: self) }
        }
    }

    func openDetails(_ event: CalendarEvent) {
        guard center.event(id: event.id) == event else { return }
        user {
            select(event)
            notch?.requestKeyFocus?()
        }
    }

    func back() { user { select(nil) } }

    private func select(_ event: CalendarEvent?) {
        loadingDetails?.cancel()
        loadingDetails = nil
        // Refreshing the open event keeps its notes on screen, and your place in them, until the new ones are ready.
        if event?.id != selectedID { details = nil }
        selectedID = event?.id
        guard let event else { return }
        detailRevision = center.eventsRevision
        if center.isPractice {
            details = .practice(for: event)
            return
        }
        loadingDetails = Task { [weak self, center] in
            let result = await center.details(for: event)
            // After another sync, keep the notes on screen: `observe()` looks them up again.
            guard let self, !Task.isCancelled, detailRevision == center.eventsRevision else { return }
            details = result
            loadingDetails = nil
        }
    }

    func openLink(_ url: URL) -> Bool {
        // While a sync refreshes the notes on screen, their links may already be gone.
        guard let event = selectedEvent, let details, loadingDetails == nil,
              detailRevision == center.eventsRevision else { return false }
        notch?.userInteracted()
        return center.open(url, in: details, for: event)
    }

    /// Runs a control's action: using the notch keeps an alert's close from shutting it.
    func user(_ action: () -> Void) {
        notch?.userInteracted()
        action()
    }

    /// The ring for the event that counts down: full at ten minutes, empty at the start.
    func ringPlan(for event: CalendarEvent) -> RingPlan {
        .drain(end: event.start, total: CalendarCenter.leadTime)
    }
}

public extension CalendarModule {
    /// A practice copy for the app window (Learn, Modules): made-up events, and Join opens nothing.
    static func practice() -> CalendarModule {
        let center = CalendarCenter.practice()
        center.start()
        return CalendarModule(center: center)
    }
}
