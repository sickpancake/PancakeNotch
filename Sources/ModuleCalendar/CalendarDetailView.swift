import CalendarCore
import NotchCore
import SwiftUI

struct CalendarDetailView: View {
    let module: CalendarModule
    let event: CalendarEvent
    let columnWidth: CGFloat
    @State private var linkMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                NotchPill(title: String(localized: "Back"), symbol: "chevron.left") { module.back() }
                    .fixedSize()
                    .help(Text("Back (Esc)"))
                Text(event.title)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .help(Text(event.title))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityValue(module.center.joined.contains(event.id)
                                        ? Text(CalendarText.joined(isPractice: module.center.isPractice)) : Text(""))
                Spacer(minLength: 0)
                CalendarCall(module: module, event: event)
            }
            HStack(alignment: .top, spacing: (CalendarLayout.columnSpacing - 1) / 2) {
                scrolling(information)
                if let details = module.details, !details.notes.characters.isEmpty {
                    Rectangle().fill(.white.opacity(0.15)).frame(width: 1)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Notes").foregroundStyle(.white.opacity(0.6))
                        scrolling(linkedText(details.notes).lineSpacing(2))
                    }
                    .frame(width: columnWidth)
                }
            }
            .font(.system(size: 12.5, weight: .medium))
            .tint(.white)
            .environment(\.openURL, OpenURLAction { url in
                open(url)
                return .handled
            })
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Event details"))
    }

    private func linkedText(_ text: AttributedString) -> Text {
        var styled = text
        for run in text.runs where run.link != nil {
            styled[run.range].underlineStyle = .single
        }
        return Text(styled)
    }

    private func scrolling(_ content: some View) -> some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content.frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var information: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(CalendarText.dateAndTime(event))
                .monospacedDigit()
            if let details = module.details {
                Text(details.calendarName)
                    .foregroundStyle(.white.opacity(0.6))
                if !details.location.characters.isEmpty { linkedText(details.location) }
                if let url = details.url {
                    Button { open(url) } label: {
                        Text(url.formatted(.url.path(.always)))
                            .underline()
                            .lineLimit(1)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint(module.center.isPractice ? Text("Practice link. Nothing opens.") : Text("Opens the website"))
                }
                if let linkMessage { Text(linkMessage).foregroundStyle(.white.opacity(0.7)) }
            } else {
                Text(module.loadingDetails == nil ? String(localized: "Couldn't load the event details.")
                     : String(localized: "Loading details…"))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private func open(_ url: URL) {
        if module.center.isPractice {
            linkMessage = String(localized: "Practice link. Nothing opens.")
        } else {
            linkMessage = module.openLink(url) ? nil : String(localized: "Couldn't open this link.")
        }
    }
}
