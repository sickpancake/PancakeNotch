import CalendarCore
import NotchCore
import SwiftUI

extension CalendarModule {
    /// Next Event (small, medium) and Agenda (large) on Home. They read only what the center already holds.
    public func homeWidget(_ kind: HomeWidgetKind, size: HomeWidgetSize, context: HomeWidgetContext) -> AnyView? {
        switch kind {
        case .nextEvent: AnyView(NextEventWidget(module: self, size: size))
        case .agenda: AnyView(AgendaWidget(module: self))
        default: nil
        }
    }
}

/// Small: the next event and when. Medium: the same with its ring and Join.
struct NextEventWidget: View {
    let module: CalendarModule
    let size: HomeWidgetSize

    var body: some View {
        let center = module.center
        let event = center.nextEvent
        Group {
            if size == .medium {
                HStack(spacing: 10) {
                    if let event, center.phase.event?.id == event.id, !module.waitsForYou {
                        // The same 30 pt ring as the Timer, AI Usage and Battery widgets.
                        CalendarRing(module: module, event: event, size: 30, lineWidth: 3)
                    } else {
                        Image(systemName: module.waitsForYou ? "video.fill" : "calendar")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(event == nil ? 0.45 : 0.85))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.08), in: Circle())
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event?.title ?? Self.none(center))
                            .font(.system(size: event == nil ? 13 : 15, weight: .semibold))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                        Text(event.map { Self.detail($0, center) } ?? module.title)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(Self.spoken(event, center)))
                    if let event, let link = event.link, center.isDue(event), !center.joined.contains(event.id) {
                        NotchRoundButton(symbol: "video.fill", label: CalendarText.join(link), prominent: true, size: 24) {
                            module.user { center.join(event) }
                        }
                        .transition(.opacity)
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                HomeSmallFace(caption: event.map { CalendarText.when($0, center) }) {
                    Image(systemName: module.waitsForYou ? "video.fill" : "calendar")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(event == nil ? 0.6 : 0.9))
                        .motionContentTransition(.symbolEffect(.replace))
                } value: {
                    Text(event?.title ?? String(localized: "None", comment: "Calendar widget: no next event"))
                        .font(.system(size: event == nil ? 17 : 13, weight: .semibold))
                        .contentTransition(.opacity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(Self.spoken(event, center)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: center.phase)
        .animation(.easeInOut(duration: 0.2), value: event?.id)
    }

    @MainActor
    static func none(_ center: CalendarCenter) -> String {
        center.isConnected ? String(localized: "Nothing left today", comment: "Calendar: no more events")
            : String(localized: "No calendar yet", comment: "Calendar widget: nothing feeds it")
    }

    /// "in 9 min · Meet", "now · Zoom", "4:00 PM · 123 Main St".
    @MainActor
    static func detail(_ event: CalendarEvent, _ center: CalendarCenter) -> String {
        [CalendarText.when(event, center), event.link?.provider.name ?? event.location].compactMap(\.self).joined(separator: " · ")
    }

    @MainActor
    static func spoken(_ event: CalendarEvent?, _ center: CalendarCenter) -> String {
        guard let event else { return none(center) }
        return String(localized: "Next event: \(event.title), \(detail(event, center))", comment: "Calendar widget, for VoiceOver")
    }
}

/// Large: what's left today, each with its start.
struct AgendaWidget: View {
    let module: CalendarModule

    var body: some View {
        let center = module.center
        VStack(alignment: .leading, spacing: 6) {
            HomeWidgetHeader(symbol: "calendar", title: String(localized: "Agenda", comment: "Home widget name")) {
                if !center.agenda.isEmpty {
                    Text(center.agenda.count, format: .number)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.55))
                        .accessibilityLabel(Text("\(center.agenda.count) events left today"))
                }
            }
            if center.agenda.isEmpty {
                HomeWidgetEmptyLine(NextEventWidget.none(center))
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(center.agenda.prefix(4)) { event in
                        let isDue = center.isDue(event)
                        HStack(spacing: 6) {
                            Text(event.title)
                                .font(.system(size: 11.5, weight: isDue ? .semibold : .medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(CalendarText.when(event, center))
                                .font(.system(size: 10.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(isDue ? 0.85 : 0.55))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(.white.opacity(isDue ? 1 : 0.8))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(CalendarText.spoken(event, center)))
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: center.agenda.map(\.id))
    }
}
