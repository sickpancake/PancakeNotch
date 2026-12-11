import AgentsCore
import AppKit
import NotchCore
import SwiftUI

struct AIUsageHubsView: View {
    let hubs: UsageHubs
    let module: AIUsageModule
    /// The hub account whose Disconnect was clicked once: a second click removes it from the hub.
    @State private var confirmingDisconnect: String?
    @State private var disconnectingAccounts: Set<String> = []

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
                    accountRow(account, in: hub, now: now)
                }
            } else if reading?.checkedAt != nil {
                note(String(localized: "No linked accounts reported by this hub."))
            }
        }
    }

    private func accountRow(_ account: UsageHubAccount, in hub: UsageHub, now: Date) -> some View {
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
                if hub.kind == .cliProxyAPI { disconnectButton(account, in: hub) }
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

    @ViewBuilder
    private func disconnectButton(_ account: UsageHubAccount, in hub: UsageHub) -> some View {
        let key = disconnectKey(account, in: hub)
        if disconnectingAccounts.contains(key) {
            note(String(localized: "Disconnecting…"))
        } else {
            let confirming = confirmingDisconnect == key
            let name = EmailPrivacy.masked(account.label)
            NotchPill(title: confirming ? String(localized: "Disconnect?", comment: "Second click confirms disconnecting a hub account")
                      : String(localized: "Disconnect"), prominent: confirming) {
                if confirming {
                    confirmingDisconnect = nil
                    disconnectingAccounts.insert(key)
                    Task { @MainActor in
                        _ = await hubs.disconnect(account, from: hub)
                        disconnectingAccounts.remove(key)
                    }
                } else {
                    confirmingDisconnect = key
                    AccessibilityNotification.Announcement(String(localized: "Disconnect \(name)? Click again to disconnect.", comment: "VoiceOver announcement after the first click arms disconnecting a usage hub account")).post()
                }
            }
            .accessibilityLabel(confirming ? Text("Disconnect \(name)?") : Text("Disconnect \(name)"))
            .accessibilityHint(Text(confirming
                ? String(localized: "Click again to remove this account from the hub.")
                : String(localized: "Removes this account from the hub. Asks once more first.")))
        }
    }

    private func disconnectKey(_ account: UsageHubAccount, in hub: UsageHub) -> String {
        "\(hub.id.uuidString)|\(account.id)"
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
