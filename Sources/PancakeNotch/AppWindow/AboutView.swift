import AppKit
import Learn
import SwiftUI

struct AboutView: View {
    let progress: LearnProgress
    @Environment(\.openURL) private var openURL
    @State private var copied = false
    @State private var copyCount = 0

    /// "PancakeNotch Version 0.7.1 (42), macOS 15.2.0": what a bug report needs.
    private static var versionForCopying: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "PancakeNotch \(AppInfo.version), macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    var body: some View {
        PageScroll {
            VStack(spacing: 0) {
                AppIcon()
                    .frame(width: 104, height: 104)
                    .background {
                        EllipticalGradient(colors: [.white.opacity(0.16), .white.opacity(0)])
                            .frame(width: 320, height: 220)
                    }
                    .accessibilityHidden(true)
                Text("PancakeNotch")
                    .font(.app(size: 30, weight: .bold))
                    .kerning(-0.4)
                    .padding(.top, 18)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Text(AppInfo.version)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Self.versionForCopying, forType: .string)
                        copied = true
                        copyCount += 1
                        AccessibilityNotification.Announcement(String(localized: "Copied", comment: "VoiceOver; the app and macOS versions were copied")).post()
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 16, height: 16)
                            // A 24 pt target around the 16 pt icon, without moving the line.
                            .padding(4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(-4)
                    .accessibilityLabel(String(localized: "Copy Version"))
                    .help(String(localized: "Copy Version"))
                    .accessibilityHint(Text("Copies the PancakeNotch and macOS versions, for a bug report."))
                }
                .font(.app(size: 13, weight: .medium))
                .foregroundStyle(AppPalette.secondaryText)
                .padding(.top, 4)
                .task(id: copyCount) {
                    guard copyCount > 0 else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    guard !Task.isCancelled else { return }
                    copied = false
                }
                Text(String(localized: "A free, open-source app that puts the top of your Mac's screen to work."))
                    .font(.app(size: 14))
                    .foregroundStyle(AppPalette.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .padding(.bottom, 36)

            SettingsCard {
                SettingsRow(
                    title: String(localized: "Source code"),
                    subtitle: String(localized: "Follow along, report a bug or help out on GitHub.")
                ) {
                    Button { openURL(AppInfo.sourceCode) } label: {
                        Label(String(localized: "View on GitHub"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
                .searchTarget("about.source")
                SettingsRow(
                    title: String(localized: "Your data stays here"),
                    subtitle: String(localized: "The numbers on Overview and Statistics are counted on this Mac and never sent anywhere.")
                ) {
                    Image(systemName: "lock")
                        .font(.app(size: 14, weight: .semibold))
                        .foregroundStyle(AppPalette.secondaryText)
                        .accessibilityHidden(true)
                }
                .searchTarget("about.privacy")
                SettingsRow(
                    title: String(localized: "Welcome"),
                    subtitle: String(localized: "The short first-run tour of the notch basics.")
                ) {
                    Button(String(localized: "Show Welcome Again")) { progress.showWelcomeAgain() }
                }
                .searchTarget("about.welcome")
                SettingsRow(
                    title: String(localized: "License"),
                    subtitle: String(localized: "Free and open source under the GPL-3.0 license.")
                ) {
                    Button { openURL(AppInfo.license) } label: {
                        Label(String(localized: "View License"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
                .searchTarget("about.license")
                SettingsRow(
                    title: String(localized: "Acknowledgements"),
                    subtitle: String(localized: "Now Playing uses mediaremote-adapter by Jonas van den Berg, under the BSD 3‑Clause license.")
                ) {
                    Button { openURL(AppInfo.nowPlayingHelperLicense) } label: {
                        Label(String(localized: "View License"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
                .searchTarget("about.acknowledgements")
                SettingsRow(
                    title: String(localized: "Automatic updates"),
                    subtitle: String(localized: "Updates use Sparkle by the Sparkle Project, under the MIT license.")
                ) {
                    Button { openURL(AppInfo.sparkleLicense) } label: {
                        Label(String(localized: "View License"), systemImage: "arrow.up.right")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                }
                .searchTarget("about.sparkle")
            }
        }
    }
}

/// The app's icon. Unbundled development builds have only a generic icon, so they show the
/// notch glyph instead.
private struct AppIcon: View {
    var body: some View {
        if Bundle.main.bundleURL.pathExtension == "app" {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
        } else {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.16), .black], startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                }
                .overlay { NotchGlyph(size: 52) }
                .padding(8)
        }
    }
}
