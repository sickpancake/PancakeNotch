import CalendarCore
import NotchCore
import SwiftUI

struct CalendarWeek: View {
    let module: CalendarModule
    @State private var hovered: Date?

    var body: some View {
        if let days = module.center.week,
           let selected = days.first(where: { $0.id == module.selectedDay }) ?? days.first {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(days) { day in
                        dayButton(day, selected: day.id == selected.id)
                    }
                }
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1).padding(.vertical, 2)
                Group {
                    if selected.events.isEmpty {
                        let weekday = selected.id.formatted(.dateTime.weekday(.wide))
                        Text(String(localized: "Nothing on \(weekday)"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        CalendarRows(module: module, events: selected.events, inWeek: true)
                    }
                }
                .id(selected.id)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .animation(.easeInOut(duration: 0.2), value: selected.id)
        } else {
            Text("Loading events…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func dayButton(_ day: CalendarWeekDay, selected: Bool) -> some View {
        Button {
            module.user { module.selectedDay = day.id }
        } label: {
            VStack(spacing: 2) {
                Text(day.id, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.6))
                Text(day.id, format: .dateTime.day())
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(selected ? .black : .white)
                    .frame(width: 22, height: 22)
                    .background(.white.opacity(selected ? 1 : hovered == day.id ? 0.13 : 0), in: Circle())
                HStack(spacing: 3) {
                    ForEach(0..<min(3, day.events.count), id: \.self) { _ in
                        Circle().fill(.white.opacity(selected ? 1 : 0.55)).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { inside in
            if inside { hovered = day.id } else if hovered == day.id { hovered = nil }
        }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .help(Text(day.id, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityLabel(Text(day.id, format: .dateTime.weekday(.wide).month().day()))
        .accessibilityValue(day.events.count == 1 ? Text("1 event") : Text("\(day.events.count) events"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
