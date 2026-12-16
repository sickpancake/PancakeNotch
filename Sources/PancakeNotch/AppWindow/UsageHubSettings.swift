import AgentsCore
import SwiftUI

struct UsageHubSettings: View {
    let hubs: UsageHubs
    @State private var adding = false
    @State private var kind: UsageHub.Kind = .cliProxyAPI
    @State private var address = ""
    @State private var name = ""
    @State private var token = ""
    @State private var problem: String?
    /// The hub whose Disconnect was clicked once: a second click removes its key.
    @State private var confirmingDisconnect: UsageHub.ID?
    @FocusState private var focusesAddress: Bool

    init(hubs: UsageHubs, adding: Bool = false) {
        self.hubs = hubs
        _adding = State(initialValue: adding)
    }

    var body: some View {
        HairlineRows {
            SettingsRow(
                title: String(localized: "Usage hubs"),
                subtitle: String(localized: "Connect CLIProxyAPI or an HTTP quota source to see each linked account in the notch.")
            ) {
                if !adding {
                    Button(String(localized: "Add Usage Hub…")) {
                        resetForm()
                        adding = true
                    }
                }
            }
            .searchTarget("aiUsage.hubs")
            if adding { form }
            if let problem {
                Text(problem)
                    .font(.app(size: 12.5))
                    .foregroundStyle(AppPalette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .settingsRowPadding()
            }
            ForEach(hubs.connections) { hub in
                let reading = hubs.readings[hub.id]
                SettingsRow(title: EmailPrivacy.masked(hub.name), subtitle: subtitle(hub, reading)) {
                    HStack(spacing: 8) {
                        Button(String(localized: "Refresh")) { hubs.refresh(hub) }
                            .disabled(reading?.isRefreshing == true)
                            .accessibilityLabel(Text("Refresh \(EmailPrivacy.masked(hub.name))"))
                        // Two clicks, like Clear Shelf: its key, if it has one, leaves the Keychain.
                        let confirming = confirmingDisconnect == hub.id
                        Button(confirming ? String(localized: "Disconnect?", comment: "Second click confirms disconnecting and removing the key")
                               : String(localized: "Disconnect")) {
                            if confirming {
                                problem = hubs.disconnect(hub)
                                confirmingDisconnect = nil
                            } else {
                                confirmingDisconnect = hub.id
                                AccessibilityNotification.Announcement(String(localized: "Disconnect \(EmailPrivacy.masked(hub.name))? Click again to disconnect.", comment: "VoiceOver announcement after the first click arms disconnecting a usage hub")).post()
                            }
                        }
                        .accessibilityLabel(confirming ? Text("Disconnect \(EmailPrivacy.masked(hub.name))?")
                                            : Text("Disconnect \(EmailPrivacy.masked(hub.name))"))
                        .accessibilityHint(Text(confirming
                            ? String(localized: "Click again to remove this hub, and its key from the Keychain if it has one.")
                            : String(localized: "Removes this hub, and its key from the Keychain if it has one. Asks once more first.")))
                    }
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Text("Source type")
                    .font(.app(size: 13.5, weight: .medium))
                MonochromeDropdown(
                    title: String(localized: "Source type"),
                    sections: [UsageHub.Kind.allCases.map { DropdownOption(value: $0, label: $0.label) }],
                    selection: $kind,
                    width: 190
                )
            }
            input {
                TextField(String(localized: "Hub name (optional)"), text: $name)
                    .accessibilityLabel(Text("Hub name (optional)"))
            }
            input {
                TextField(kind == .cliProxyAPI ? String(localized: "CLIProxyAPI base URL") : String(localized: "Quota endpoint URL"),
                          text: $address)
                    .accessibilityLabel(Text(kind == .cliProxyAPI ? String(localized: "CLIProxyAPI base URL") : String(localized: "Quota endpoint URL")))
                    .focused($focusesAddress)
                    .onGeometryChange(for: Bool.self) { $0.size.width > 0 && $0.size.height > 0 } action: { isLaidOut in
                        // The inserted field can take focus once the form has laid it out.
                        if isLaidOut { focusesAddress = true }
                    }
            }
            input {
                SecureField(kind == .cliProxyAPI ? String(localized: "Management key") : String(localized: "Bearer token (optional)"),
                            text: $token)
                    .accessibilityLabel(Text(kind == .cliProxyAPI ? String(localized: "Management key") : String(localized: "Bearer token (optional)")))
            }
            Text(kind == .cliProxyAPI
                 ? String(localized: "Enter the hub's base URL and management key. The key stays in your Keychain and is sent to this hub.")
                 : String(localized: "Enter a GET endpoint that returns version 1 accounts and quota windows."))
                .font(.app(size: 12.5))
                .foregroundStyle(AppPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Link(String(localized: "Usage hub setup help"), destination: HelpLinks.url(.aiUsageHubs))
                Spacer()
                // While this is the sheet's only Esc owner, the key cancels the form wherever focus is in the sheet.
                Button(String(localized: "Cancel"), action: resetForm)
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Connect"), action: connect)
                    .buttonStyle(ProminentPillButtonStyle())
                    .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (kind == .cliProxyAPI && token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    .accessibilityLabel(Text("Connect usage hub"))
            }
        }
        .settingsRowPadding()
        .onExitCommand(perform: resetForm)
        .settingsFormOwnsEscape(true)
    }

    private func input<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .textFieldStyle(.plain)
            .font(.app(size: 13.5, weight: .medium))
            .foregroundStyle(AppPalette.primaryText)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(AppPalette.hover, in: .rect(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AppPalette.hairlineStrong))
    }

    private func subtitle(_ hub: UsageHub, _ reading: UsageHubs.Reading?) -> String {
        let host = hub.url.host ?? hub.kind.label
        let address = hub.url.port.map { "\(host):\($0)" } ?? host
        if reading?.isRefreshing == true { return String(localized: "\(address) · Refreshing…") }
        if let problem = reading?.problem { return String(localized: "\(address) · \(problem)") }
        if let reading, reading.checkedAt != nil {
            let count = reading.accounts.count
            return count == 1 ? String(localized: "\(address) · 1 linked account")
                : String(localized: "\(address) · \(count) linked accounts")
        }
        return hub.name == address ? hub.kind.label : "\(address) · \(hub.kind.label)"
    }

    private func connect() {
        problem = hubs.connect(kind: kind, address: address, name: name, token: token)
        if problem == nil { resetForm() }
    }

    private func resetForm() {
        focusesAddress = false
        adding = false
        kind = .cliProxyAPI
        address = ""
        name = ""
        token = ""
        problem = nil
    }
}
