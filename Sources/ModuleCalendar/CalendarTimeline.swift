import CalendarCore
import NotchCore
import SwiftUI

struct TimelinePlan {
    struct Block: Identifiable {
        let event: CalendarEvent
        var row: Int?
        var id: String { event.id }
    }

    let span: DateInterval
    let allDay: [CalendarEvent]
    private(set) var blocks: [Block] = []
    private(set) var overflow = 0

    // CalendarCenter supplies today's events in start order, including ones that have ended.
    init(events: [CalendarEvent], now: Date, calendar: Calendar = .autoupdatingCurrent) {
        let day = calendar.dateInterval(of: .day, for: now) ?? DateInterval(start: calendar.startOfDay(for: now), duration: 86400)
        var start = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now) ?? day.start
        var end = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now) ?? day.end
        allDay = events.filter(\.isAllDay)
        var free = [Date.distantPast, Date.distantPast]
        for event in events where !event.isAllDay {
            if event.start < start {
                start = max(day.start, calendar.dateInterval(of: .hour, for: event.start)?.start ?? event.start)
            }
            if event.end > end {
                let hour = calendar.dateInterval(of: .hour, for: event.end)
                end = min(day.end, hour?.start == event.end ? event.end : hour?.end ?? event.end)
            }
            guard let row = free.firstIndex(where: { $0 <= event.start }) else {
                // The count opens Up Next, which only has events that haven't finished.
                if event.end > now { overflow += 1 }
                continue
            }
            let split = free[1 - row] > event.start
            if split, let last = blocks.indices.last, blocks[last].row == nil { blocks[last].row = 0 }
            blocks.append(Block(event: event, row: split ? row : nil))
            free[row] = event.end
        }
        span = DateInterval(start: start, end: end)
    }

    func fraction(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(span.start) / span.duration))
    }

    func ticks(width: CGFloat) -> [Date] {
        let spacing = max(2, ceil(span.duration / 3600 / max(1, floor(width / 72)))) * 3600
        var result = [span.start]
        while let last = result.last, span.end.timeIntervalSince(last) >= spacing * 1.75 {
            result.append(last + spacing)
        }
        return result + [span.end]
    }
}

struct CalendarTimeline: View {
    let module: CalendarModule
    @State private var pointed: String?

    var body: some View {
        let center = module.center
        let events = center.todayEvents
        let plan = TimelinePlan(events: events, now: center.now)
        let event = events.first { $0.id == pointed } ?? events.first { !$0.isAllDay && $0.end > center.now }
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if let event {
                    HStack(spacing: 10) {
                        Text(event.title)
                            .font(.system(size: 14, weight: .semibold))
                        Text(CalendarText.range(event))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.6))
                            .fixedSize()
                    }
                    .frame(height: 24)
                    .calendarDetails(event, in: module)
                    CalendarCall(module: module, event: event)
                } else {
                    Text(events.isEmpty ? String(localized: "Nothing planned today") : String(localized: "No more timed events"))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                if plan.overflow > 0 {
                    more(String(localized: "+\(plan.overflow) more"))
                }
                if plan.allDay.count > 1 {
                    more(String(localized: "\(plan.allDay.count) all day"))
                } else if let holiday = plan.allDay.first {
                    Text(holiday.title)
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(height: 24)
                        .calendarDetails(holiday, in: module)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .contentTransition(.opacity)
            .animation(.easeInOut(duration: 0.15), value: event?.id)
            .frame(height: 24)
            GeometryReader { proxy in
                chart(plan, width: proxy.size.width, height: max(0, proxy.size.height - 25))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        // Keep the event above the blocks while the pointer travels to its Join button.
        .onHover { if !$0 { pointed = nil } }
    }

    private func more(_ title: String) -> some View {
        Button(title) { module.show(.upNext) }
            .buttonStyle(PressableStyle())
            .fixedSize()
            .help(Text("Show in Up Next"))
            .accessibilityHint(Text("Show in Up Next"))
    }

    private func chart(_ plan: TimelinePlan, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            let baseline = height + 5
            Rectangle().fill(.white.opacity(0.25)).frame(width: width, height: 1).offset(y: baseline)
            ForEach(plan.ticks(width: width), id: \.self) { date in
                let x = plan.fraction(date) * width
                Rectangle().fill(.white.opacity(0.45)).frame(width: 1, height: 4).offset(x: x, y: baseline)
                Text(date, format: .dateTime.hour())
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 54, alignment: date == plan.span.start ? .leading : date == plan.span.end ? .trailing : .center)
                    .offset(x: min(width - 54, max(0, x - 27)), y: baseline + 7)
            }
            if module.isSnapshot {
                if plan.span.contains(module.center.now) {
                    let x = plan.fraction(module.center.now) * width
                    Rectangle().frame(width: 2, height: baseline).offset(x: x - 1)
                    Circle().frame(width: 7, height: 7).offset(x: x - 3.5, y: baseline - 3.5)
                }
            } else if module.notch?.isOnScreen != false {
                TimelineMarker(span: plan.span, width: width, height: baseline, now: module.center.now)
                    .id(module.center.clockEpoch)
                    .frame(width: width, height: baseline + 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            ForEach(plan.blocks) { block in
                let start = plan.fraction(block.event.start) * width
                let length = max(2, plan.fraction(block.event.end) * width - start - 2)
                let h = block.row == nil ? height : (height - 4) / 2
                blockView(block, width: length, height: h)
                    .offset(x: min(width - length, start + 1), y: block.row == 1 ? h + 4 : 0)
            }
        }
    }

    private func blockView(_ block: TimelinePlan.Block, width: CGFloat, height: CGFloat) -> some View {
        let event = block.event
        let current = module.center.isNow(event)
        let past = event.end <= module.center.now
        let shape = RoundedRectangle(cornerRadius: min(9, width / 3), style: .continuous)
        return shape
            .fill(.white.opacity(current ? 1 : 0.16))
            .overlay {
                if width >= 32 {
                    Text(event.title)
                        .foregroundStyle(current ? .black : .white)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(block.row == nil && width >= 50 ? 2 : 1)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                }
            }
            .overlay { shape.strokeBorder(.white.opacity(pointed == event.id ? 0.85 : 0.25)) }
            .frame(width: width, height: height)
            .opacity(past && pointed != event.id ? 0.45 : 1)
            .calendarDetails(event, in: module)
            .onHover { if $0 { pointed = event.id } }
    }
}

// Like the countdown ring, move a pixel at a time on the render server, with no app timer.
private struct TimelineMarker: NSViewRepresentable {
    let span: DateInterval
    let width: CGFloat
    let height: CGFloat
    let now: Date

    func makeCoordinator() -> CAShapeLayer { CAShapeLayer() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        // Keep the parked marker outside the chart until the first hour starts.
        view.layer?.masksToBounds = true
        view.layer?.addSublayer(context.coordinator)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let marker = context.coordinator
        marker.removeAllAnimations()
        guard now < span.end else { return }
        let path = CGMutablePath()
        path.addRect(CGRect(x: -1, y: 4, width: 2, height: height))
        path.addEllipse(in: CGRect(x: -3.5, y: 0.5, width: 7, height: 7))
        marker.path = path
        marker.fillColor = NSColor.white.cgColor
        marker.position.x = -10
        let seconds = span.end.timeIntervalSince(max(now, span.start))
        let fraction = seconds / span.duration
        let steps = RingSteps.make(fraction: fraction, seconds: seconds, travelPixels: width * fraction * context.environment.displayScale)
        let animation = CAKeyframeAnimation(keyPath: "position.x")
        animation.values = steps.values.map { width * (1 - $0) }
        animation.keyTimes = steps.times.map { NSNumber(value: $0) }
        animation.calculationMode = .discrete
        animation.beginTime = CACurrentMediaTime() + max(0, span.start.timeIntervalSince(now))
        animation.duration = seconds
        marker.add(animation, forKey: "now")
    }
}
