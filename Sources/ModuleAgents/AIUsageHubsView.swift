import AgentsCore
import NotchCore
import SwiftUI

struct AIUsageHubsView: View {
    let hubs: UsageHubs
    let module: AIUsageModule

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Usage hubs")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NotchRoundButton(symbol: "arrow.clockwise", label: String(localized: "Refresh usage hubs"), size: 24) {
                    hubs.refreshAll()
                }
                .disabled(hubs.connections.allSatisfy { hubs.readings[$0.id]?.isRefreshing == true })
            }
            PanelScroll(isSnapshot: module.isSnapshot) {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(hubs.connections) { hub in
                            source(hub, reading: hubs.readings[hub.id], now: context.date)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, AgentsLayout.sidePadding)
        .padding(.top, 4)
        .padding(.bottom, AgentsLayout.bottomPadding)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { hubs.refreshAll() }
    }

    private func source(_ hub: UsageHub, reading: UsageHubs.Reading?, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                PrivateText(hub.name, revealed: module.revealsEmails, toggle: module.toggleEmails)
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if reading?.isRefreshing == true {
                    note(String(localized: "Refreshing…"))
                } else if let checkedAt = reading?.checkedAt {
                    note(String(localized: "As of \(checkedAt.formatted(date: .abbreviated, time: .shortened))"))
                }
            }
            if let problem = reading?.problem { note(problem) }
            if let reading, !reading.accounts.isEmpty {
                ForEach(reading.accounts) { account in
                    accountRow(account, now: now)
                }
            } else if reading?.checkedAt != nil {
                note(String(localized: "No linked accounts reported by this hub."))
            }
        }
    }

    private func accountRow(_ account: UsageHubAccount, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                PrivateText(account.label, revealed: module.revealsEmails, toggle: module.toggleEmails)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let email = account.email, email != account.label {
                    PrivateText(email, revealed: module.revealsEmails, toggle: module.toggleEmails)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let provider = account.provider { note(provider) }
            }
            if account.isDisabled {
                note(String(localized: "Disabled on the hub"))
            } else if account.windows.isEmpty {
                note(String(localized: "Quota unavailable"))
            }
            ForEach(account.windows) { window in
                let remaining = 100 - window.usedPercent
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(window.label).font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        note(String(localized: "\(AIUsageText.percent(remaining))% left"))
                    }
                    LeftBar(left: remaining, pace: nil, height: 4)
                    if let reset = window.resetsAt {
                        note(resetLabel(reset, now: now))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let successful = account.successfulRequests, let failed = account.failedRequests {
                note(String(localized: "Hub requests: \(successful.formatted()) succeeded · \(failed.formatted()) failed"))
            }
        }
        .padding(8)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    private func resetLabel(_ reset: Date, now: Date) -> String {
        if reset.timeIntervalSince(now) >= 7 * 86_400 {
            return String(localized: "resets \(reset.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
        }
        return AIUsageText.reset(reset, now: now) ?? String(localized: "Reset due · refresh to update")
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.65))
    }
}
