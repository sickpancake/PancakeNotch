import CalendarCore
import NotchCore
import SwiftUI

/// The band clears the camera and the module tabs in every layout.
struct CalendarLayout: Equatable {
    static let sidePadding: CGFloat = 20
    static let bottomPadding: CGFloat = 14
    static let columnSpacing: CGFloat = 28

    let body: CGSize
    let bandHeight: CGFloat
    let notchWidth: CGFloat

    init(_ layout: NotchLayout) {
        body = layout.bodySize(for: .expanded)
        bandHeight = layout.geometry.notchRect.height
        notchWidth = layout.bandCenterWidth
    }

    var bandSideWidth: CGFloat { max(0, (body.width - notchWidth) / 2 - Self.sidePadding) }
    /// Half the panel each for the next event and the rest.
    var columnWidth: CGFloat { (body.width - 2 * Self.sidePadding - Self.columnSpacing) / 2 }
}

struct CalendarView: View {
    let module: CalendarModule
    let layout: CalendarLayout

    var body: some View {
        VStack(spacing: 0) {
            band
                .frame(height: layout.bandHeight)
                .padding(.horizontal, CalendarLayout.sidePadding)
            ZStack {
                if !module.center.isConnected {
                    CalendarEmpty(module: module)
                } else if let event = module.selectedEvent {
                    CalendarDetailView(module: module, event: event, columnWidth: layout.columnWidth)
                        .id(event.id)
                } else {
                    switch module.page {
                    case .upNext: upNext
                    case .timeline: CalendarTimeline(module: module)
                    case .week: CalendarWeek(module: module)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: module.page)
            .animation(.easeInOut(duration: 0.2), value: module.selectedEvent?.id)
            .padding(.top, 6)
            .padding(.horizontal, CalendarLayout.sidePadding)
            .padding(.bottom, CalendarLayout.bottomPadding)
            .frame(maxHeight: .infinity)
        }
        .frame(width: layout.body.width, height: layout.body.height, alignment: .top)
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Calendar"))
    }

    private var upNext: some View {
        let center = module.center
        let next = center.nextEvent ?? center.agenda.first
        let later = center.agenda.filter { $0.id != next?.id }
        // Whole-day ones last: they aren't what comes next.
        let rest = later.filter { !$0.isAllDay } + later.filter(\.isAllDay)
        return Group {
            if let next {
                HStack(spacing: CalendarLayout.columnSpacing) {
                    CalendarNext(module: module, event: next)
                        .id(next.id)
                        .transition(.opacity)
                    if !rest.isEmpty {
                        CalendarRows(module: module, events: rest)
                            .frame(width: layout.columnWidth)
                            .transition(.opacity)
                    }
                }
            } else {
                CalendarEmpty(module: module)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: center.agenda.map(\.id))
        .animation(.easeInOut(duration: 0.25), value: next?.id)
    }

    private var band: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Color.clear.frame(width: layout.notchWidth)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if module.center.isConnected, module.selectedEvent == nil {
                    NotchRoundButton(symbol: module.page.symbol, label: module.page.switchLabel, size: 24) {
                        module.show(module.page.next)
                    }
                    // The animated symbol swap alone takes about 75 MB of graphics memory; the limit is 100 in all (ADR-0006).
                    .transaction(value: module.page) { $0.disablesAnimations = true }
                    if !module.center.isPractice, let notch = module.notch, notch.openAppPage != nil {
                        NotchRoundButton(symbol: "plus", label: String(localized: "Add Event"), size: 24) {
                            notch.openModuleCard(module.moduleID)
                        }
                    }
                }
            }
            .notchBandRightSide(width: layout.bandSideWidth)
        }
    }
}

extension View {
    func calendarDetails(_ event: CalendarEvent, in module: CalendarModule) -> some View {
        Button { module.openDetails(event) } label: {
            contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(Text(CalendarText.tip(event) + "\n" + String(localized: "Click for details")))
        .accessibilityLabel(Text(CalendarText.spoken(event, module.center)))
        .accessibilityHint(Text("Shows event details"))
    }
}

/// Nothing to show: no calendar feeds it yet, or the day is done.
private struct CalendarEmpty: View {
    let module: CalendarModule

    var body: some View {
        let isConnected = module.center.isConnected
        VStack(spacing: 8) {
            Image(systemName: isConnected ? "calendar.badge.checkmark" : "calendar")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .accessibilityHidden(true)
            if !isConnected, let notch = module.notch, notch.openAppPage != nil, !module.center.isPractice {
                NotchPill(title: String(localized: "Connect Apple Calendar"), prominent: true) {
                    notch.openModuleCard(module.moduleID)
                }
            } else {
                Text(isConnected ? String(localized: "Nothing left today", comment: "Calendar: no more events")
                     : String(localized: "No calendar connected yet", comment: "Calendar: nothing feeds it"))
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// The next event: when, what, and Join when it has a call (else where). Join is white once it's due.
private struct CalendarNext: View {
    let module: CalendarModule
    let event: CalendarEvent

    var body: some View {
        let center = module.center
        let isDue = center.isDue(event)
        VStack(alignment: .leading, spacing: 3) {
            VStack(alignment: .leading, spacing: 3) {
                Text(CalendarText.line(event, center))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(isDue ? 0.8 : 0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                Text(event.title)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if event.link == nil, let location = event.location, !location.isEmpty {
                    Text(location)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .calendarDetails(event, in: module)
            if event.link != nil {
                CalendarCall(module: module, event: event)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.2), value: center.phase)
        .animation(.easeInOut(duration: 0.2), value: center.joined)
        .accessibilityElement(children: .contain)
    }
}

struct CalendarCall: View {
    let module: CalendarModule
    let event: CalendarEvent

    var body: some View {
        let center = module.center
        if let link = event.link, event.end > center.now {
            HStack(spacing: 6) {
                if center.joined.contains(event.id) {
                    Label(CalendarText.joined(isPractice: center.isPractice), systemImage: "checkmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(height: 24)
                        .accessibilityHidden(true) // The event's spoken title includes this status.
                        .transition(.opacity)
                } else {
                    NotchPill(title: CalendarText.join(link), symbol: "video.fill", prominent: center.isDue(event)) {
                        module.user { center.join(event) }
                    }
                    .fixedSize()
                    .accessibilityHint(center.isPractice ? Text("A practice call: nothing opens") : Text("Opens the meeting link"))
                    .transition(.opacity)
                }
                if module.waitsForYou, center.phase.event?.id == event.id {
                    NotchRoundButton(symbol: "xmark", label: String(localized: "Not Now", comment: "Calendar: stop asking about this call"), size: 24) {
                        module.user { center.dismiss(event) }
                    }
                    .transition(.opacity)
                }
            }
        }
    }
}

struct CalendarRows: View {
    let module: CalendarModule
    let events: [CalendarEvent]
    var inWeek = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }.scrollIndicators(.never)
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(events) { CalendarRow(module: module, event: $0, inWeek: inWeek) }
        }
    }
}

private struct CalendarRow: View {
    let module: CalendarModule
    let event: CalendarEvent
    let inWeek: Bool

    var body: some View {
        let center = module.center
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(event.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(inWeek ? CalendarText.range(event) : CalendarText.when(event, center))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(height: inWeek ? 26 : 28)
            .calendarDetails(event, in: module)
            if inWeek {
                CalendarCall(module: module, event: event)
            } else if let link = event.link, center.isDue(event), !center.joined.contains(event.id) {
                NotchRoundButton(symbol: "video.fill", label: CalendarText.join(link), prominent: true, size: 20) {
                    module.user { center.join(event) }
                }
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
    }
}
