import CalendarCore
import NotchCore
import SwiftUI

/// Where things sit in the open Calendar panel: a band beside the hardware notch with the day's count,
/// then the events side by side under it.
struct CalendarLayout: Equatable {
    static let sidePadding: CGFloat = 20
    static let bottomPadding: CGFloat = 14
    static let cardSpacing: CGFloat = 8
    /// As many events as sit side by side; the band counts the rest.
    static let shown = 3

    let body: CGSize
    let bandHeight: CGFloat
    let notchWidth: CGFloat

    init(_ layout: NotchLayout) {
        body = layout.bodySize(for: .expanded)
        bandHeight = layout.geometry.notchRect.height
        notchWidth = layout.geometry.notchRect.width
    }

    var bandSideWidth: CGFloat { max(0, (body.width - notchWidth) / 2 - Self.sidePadding) }
}

/// The open Calendar page: what's left today, the next one first, each with its time, place and Join.
struct CalendarView: View {
    let module: CalendarModule
    let layout: CalendarLayout

    var body: some View {
        let center = module.center
        let events = center.agenda
        VStack(spacing: 0) {
            band
                .frame(height: layout.bandHeight)
                .padding(.horizontal, CalendarLayout.sidePadding)
            Group {
                if events.isEmpty {
                    CalendarEmpty(module: module)
                        .transition(.opacity)
                } else if events.count > CalendarLayout.shown {
                    let width = (layout.body.width - 2 * CalendarLayout.sidePadding - 2 * CalendarLayout.cardSpacing) / 3
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: CalendarLayout.cardSpacing) {
                                ForEach(events) { event in
                                    CalendarCard(module: module, event: event).frame(width: width)
                                }
                            }
                        }
                        // The next timed event, so all-day ones don't keep it off screen.
                        .onChange(of: center.nextEvent?.id, initial: true) { _, id in
                            if let id { proxy.scrollTo(id, anchor: .leading) }
                        }
                    }
                } else {
                    HStack(spacing: CalendarLayout.cardSpacing) {
                        ForEach(events) { event in
                            CalendarCard(module: module, event: event)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .padding(.top, 6)
            .padding(.horizontal, CalendarLayout.sidePadding)
            .padding(.bottom, CalendarLayout.bottomPadding)
            .frame(maxHeight: .infinity)
        }
        .animation(.easeInOut(duration: 0.25), value: events.map(\.id))
        .frame(width: layout.body.width, height: layout.body.height, alignment: .top)
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Calendar"))
    }

    /// Beside the notch: nothing on the left (the module tabs live there), how many are left on the right.
    private var band: some View {
        let count = module.center.agenda.count
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            Color.clear.frame(width: layout.notchWidth)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                if count > 0 {
                    // The tab beside the camera can leave room for the number alone.
                    ViewThatFits(in: .horizontal) {
                        Text(CalendarText.left(count))
                        Text(verbatim: "\(count)")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .motionContentTransition(.numericText(countsDown: true))
                    .animation(.easeInOut(duration: 0.2), value: count)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("\(count) events left today"))
                }
                if module.center.isConnected, !module.center.isPractice, let notch = module.notch, notch.openAppPage != nil {
                    NotchRoundButton(symbol: "plus", label: String(localized: "Add Event"), size: 24) {
                        notch.openModuleCard(module.moduleID)
                    }
                    .padding(.leading, 8)
                }
            }
            .notchBandRightSide(width: layout.bandSideWidth)
        }
    }
}

/// Nothing to show: no calendar feeds it yet, or the day is done.
private struct CalendarEmpty: View {
    let module: CalendarModule

    var body: some View {
        let isConnected = module.center.isConnected
        VStack(spacing: 4) {
            Image(systemName: isConnected ? "calendar.badge.checkmark" : "calendar")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            Text(isConnected ? String(localized: "Nothing left today", comment: "Calendar: no more events")
                 : String(localized: "No calendar connected yet", comment: "Calendar: nothing feeds it"))
                .font(.system(size: 13, weight: .semibold))
            if !isConnected, let notch = module.notch, notch.openAppPage != nil, !module.center.isPractice {
                NotchPill(title: String(localized: "Connect Apple Calendar"), prominent: true) {
                    notch.openModuleCard(module.moduleID)
                }
            } else {
                Text(isConnected ? String(localized: "Your next event shows here.") : String(localized: "Connect Apple Calendar under Modules → Calendar."))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// One event: when, what, where, and Join when it has a call. The one that's due is brighter, and its Join is white.
private struct CalendarCard: View {
    let module: CalendarModule
    let event: CalendarEvent

    var body: some View {
        let center = module.center
        let isDue = center.isDue(event)
        let isNow = center.isNow(event)
        let waits = module.waitsForYou && center.phase.event?.id == event.id
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if !isNow, center.phase.event?.id == event.id {
                    CalendarRing(module: module, event: event, size: 11, lineWidth: 1.5)
                        .transition(.opacity)
                }
                Text(CalendarText.line(event, center))
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(isDue ? 0.8 : 0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
            }
            .accessibilityHidden(true)
            Text(event.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(CalendarText.spoken(event, center)))
            Spacer(minLength: 0)
            if let link = event.link {
                HStack(spacing: 6) {
                    if center.joined.contains(event.id) {
                        Label(CalendarText.joined(isPractice: center.isPractice), systemImage: "checkmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .frame(height: 24)
                            .accessibilityHidden(true) // The event's spoken title includes this status.
                            .transition(.opacity)
                    } else {
                        // Beside Not Now a third of the panel can't hold "Join Meet": "Join" alone then.
                        ViewThatFits(in: .horizontal) {
                            ForEach([CalendarText.join(link), String(localized: "Join", comment: "Calendar: join the video call, when the provider's name doesn't fit")], id: \.self) { title in
                                NotchPill(title: title, symbol: "video.fill", prominent: isDue) {
                                    module.user { center.join(event) }
                                }
                                .fixedSize()
                            }
                        }
                        .accessibilityLabel(Text(CalendarText.join(link)))
                        .accessibilityHint(center.isPractice ? Text("A practice call: nothing opens") : Text("Opens the meeting link"))
                        .transition(.opacity)
                    }
                    if waits {
                        NotchRoundButton(symbol: "xmark", label: String(localized: "Not Now", comment: "Calendar: stop asking about this call"), size: 24) {
                            module.user { center.dismiss(event) }
                        }
                        .transition(.opacity)
                    }
                }
            } else if let location = event.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .frame(height: 24)
                    .accessibilityHidden(true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(isDue ? 0.1 : 0.06), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(isDue ? 0.14 : 0.06), lineWidth: 1))
        .animation(.easeInOut(duration: 0.2), value: center.phase)
        .animation(.easeInOut(duration: 0.2), value: center.joined)
        .accessibilityElement(children: .contain)
    }
}
