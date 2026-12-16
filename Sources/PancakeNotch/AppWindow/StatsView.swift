import AgentsCore
import AppKit
import Charts
import NotchCore
import Stats
import SwiftUI

/// The Statistics page (ADR-0018): what was listened to and watched, how the notch is used, and how much memory
/// and CPU PancakeNotch itself takes. Everything comes from the local statistics file; nothing is
/// sent anywhere. The only thing that refreshes on its own is the live memory and CPU read-out,
/// once a second and only while this page is on screen.
struct StatsView: View {
    let store: StatsStore
    /// AI Usage's data and switch: its section shows only while AI Usage is on.
    let usage: UsageCenter
    let agentsSettings: AgentsSettings
    /// The Now Playing helper's process id, for the live memory figure (nil when it isn't running).
    let helperPID: () -> pid_t?

    @State private var range: StatsRange = .week
    @State private var summary: StatsSummary?
    /// The listening, watching and usage sections fade in once the first summary has loaded.
    @State private var isShown = false
    /// Clear Statistics just ran: says so until the page is left.
    @State private var justCleared = false
    /// Bumped after Clear, so the summary loads again.
    @State private var generation = 0
    @State private var apps: [String: ListeningApp] = [:]
    /// Which half of Media shows.
    @State private var media: PlaysSection = .listening
    @State private var confirmingClear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let data = summary ?? .empty
        AppPage(
            title: String(localized: "Statistics"),
            subtitle: String(localized: "What you listened to and watched, and how you use the notch. Kept only on this Mac.")
        ) {
            // Up here because it sets the time for everything on the page, memory history included.
            MonochromeSegmented(
                title: String(localized: "Time range"),
                options: StatsRange.allCases.map { (value: $0, label: $0.label) },
                selection: $range
            )
        } content: {
            // Listening and watching share one section, one at a time, so the page stays short.
            StatsSection(title: String(localized: "Media")) {
                MonochromeSegmented(
                    title: String(localized: "Media"),
                    options: PlaysSection.allCases.map { (value: $0, label: $0.label) },
                    selection: $media
                )
            } content: {
                PlaysContent(section: media, plays: media == .listening ? data.listening : data.watching,
                             days: data.days, range: range, apps: apps)
                    .id(media)
                    .transition(.opacity)
            }
            .searchTarget("statistics.media", cornerRadius: 24, inset: -8)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: media)
            .opacity(isShown ? 1 : 0)
            .accessibilityHidden(!isShown)

            StatsSection(title: String(localized: "Usage")) {
                UsageContent(summary: data, range: range)
            }
            .searchTarget("statistics.usage", cornerRadius: 24, inset: -8)
            .opacity(isShown ? 1 : 0)
            .accessibilityHidden(!isShown)

            if agentsSettings.usageEnabled {
                StatsSection(title: String(localized: "AI usage")) {
                    AIUsageContent(usage: usage, range: range)
                }
                .searchTarget("statistics.aiUsage", cornerRadius: 24, inset: -8)
            }

            StatsSection(title: String(localized: "App health")) {
                HealthContent(samples: data.health, range: range, helperPID: helperPID)
            }
            .searchTarget("statistics.health", cornerRadius: 24, inset: -8)

            SettingsCard {
                SettingsRow(
                    title: String(localized: "Your statistics"),
                    subtitle: justCleared
                        ? String(localized: "Cleared. New statistics start from now.")
                        : String(localized: "Kept for 90 days, only on this Mac. Nothing is ever sent anywhere.")
                ) {
                    // Two clicks, like Clear Shelf.
                    Button(confirmingClear ? String(localized: "Clear All Statistics?") : String(localized: "Clear Statistics")) {
                        if confirmingClear {
                            usage.statisticsWillClear()
                            store.clear()
                            usage.statisticsCleared()
                            generation += 1
                            justCleared = true
                            AccessibilityNotification.Announcement(String(localized: "Statistics cleared")).post()
                        }
                        confirmingClear.toggle()
                    }
                    .accessibilityHint(Text(confirmingClear
                        ? String(localized: "Click again to delete all statistics.")
                        : String(localized: "Deletes everything on this page. Asks once more first.")))
                }
                .searchTarget("statistics.clear")
            }
        }
        .task(id: LoadKey(range: range, generation: generation)) {
            let loaded = await store.summary(days: range.days)
            guard !Task.isCancelled else { return }
            var resolved = apps
            for app in loaded.listening.topApps + loaded.watching.topApps where resolved[app.id] == nil {
                resolved[app.id] = ListeningApp.resolve(app.id)
            }
            apps = resolved
            // The first summary fills the sections while they're still hidden, so their "Nothing yet"
            // cards don't cross-fade with the real numbers as the page appears. Media starts on what
            // there is: someone who only watches sees Watching.
            if summary == nil {
                summary = loaded
                if loaded.listening.totalPlays == 0, loaded.watching.totalPlays > 0 { media = .watching }
            }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                summary = loaded
                isShown = true
            }
        }
        .onChange(of: range) { confirmingClear = false }
        .onDisappear { confirmingClear = false }
    }
}

// MARK: - Range

private enum StatsRange: Int, Hashable, CaseIterable {
    case week = 7
    case month = 30
    case quarter = 90

    var days: Int { rawValue }

    var label: String {
        switch self {
        case .week: String(localized: "7 days")
        case .month: String(localized: "30 days")
        case .quarter: String(localized: "90 days")
        }
    }

    /// Under the big numbers: "in the last 7 days".
    var caption: String {
        switch self {
        case .week: String(localized: "in the last 7 days")
        case .month: String(localized: "in the last 30 days")
        case .quarter: String(localized: "in the last 90 days")
        }
    }

    /// Every how many days the charts label a bar, counting back from today.
    var labelStride: Int {
        switch self {
        case .week: 1
        case .month: 7
        case .quarter: 15
        }
    }
}

private struct LoadKey: Hashable {
    let range: StatsRange
    let generation: Int
}

// MARK: - Listening and watching

/// Which half of Media shows (ads are never counted, so they have none).
private enum PlaysSection: Hashable, CaseIterable {
    case listening, watching

    var label: String {
        switch self {
        case .listening: String(localized: "Listening")
        case .watching: String(localized: "Watching")
        }
    }
}

/// The words that differ between the Listening and Watching sections; everything else is shared.
private struct PlaysWording {
    let empty: String
    let emptySymbol: String
    let timeLabel: String
    let timeSymbol: String
    let perDayHours: String
    let perDayMinutes: String
    let top: String
    let creators: String
    let noApp: String
    /// "4 h 12 min listened"
    let appTime: (String) -> String
    let footnote: String

    static func of(_ section: PlaysSection) -> PlaysWording {
        switch section {
        case .listening:
            PlaysWording(
                empty: String(localized: "Nothing yet. Play music, a podcast or an audiobook and it shows up here."),
                emptySymbol: "music.note",
                timeLabel: String(localized: "Time listened"),
                timeSymbol: "headphones",
                perDayHours: String(localized: "Hours listened per day"),
                perDayMinutes: String(localized: "Minutes listened per day"),
                top: String(localized: "Most played"),
                creators: String(localized: "Top artists"),
                noApp: String(localized: "No app known yet."),
                appTime: { String(localized: "\($0) listened") },
                footnote: String(localized: "Music, podcasts and audiobooks; videos are under Watching. A play is 5 seconds or more without a pause.")
            )
        case .watching:
            PlaysWording(
                empty: String(localized: "Nothing yet. Watch a video or a stream, like YouTube or Twitch, and it shows up here."),
                emptySymbol: "play.rectangle",
                timeLabel: String(localized: "Time watched"),
                timeSymbol: "play.rectangle",
                perDayHours: String(localized: "Hours watched per day"),
                perDayMinutes: String(localized: "Minutes watched per day"),
                top: String(localized: "Most watched"),
                creators: String(localized: "Top channels"),
                noApp: String(localized: "No app known yet."),
                appTime: { String(localized: "\($0) watched") },
                footnote: String(localized: "Videos and streams, like YouTube or Twitch. Music on the web that names its album (YouTube Music, Spotify) counts as Listening. A play is 5 seconds or more without a pause.")
            )
        }
    }
}

/// One kind of plays: totals, time per day, the top songs or videos, artists or channels, and apps.
private struct PlaysContent: View {
    let section: PlaysSection
    let plays: PlaySummary
    let days: [Date]
    let range: StatsRange
    let apps: [String: ListeningApp]

    var body: some View {
        let words = PlaysWording.of(section)
        if plays.totalPlays == 0 {
            EmptyCard(symbol: words.emptySymbol, text: words.empty)
        } else {
            HStack(spacing: 12) {
                StatsTile(
                    label: words.timeLabel,
                    symbol: words.timeSymbol,
                    value: StatsFormat.duration(plays.totalSeconds),
                    caption: range.caption
                )
                StatsTile(
                    label: String(localized: "Plays"),
                    symbol: section == .listening ? "music.note" : "play",
                    value: plays.totalPlays.formatted(),
                    caption: range.caption
                )
                topAppTile(words)
            }
            .fixedSize(horizontal: false, vertical: true)

            let hours = (plays.secondsPerDay.max() ?? 0) > 3 * 3_600
            DailyBarCard(
                title: hours ? words.perDayHours : words.perDayMinutes,
                days: days,
                values: plays.secondsPerDay.map { hours ? $0 / 3_600 : $0 / 60 },
                range: range,
                minimumTop: hours ? 4 : 10,
                axisName: hours ? String(localized: "Hours") : String(localized: "Minutes"),
                valueText: { value in StatsFormat.duration(hours ? value * 3_600 : value * 60) },
                detail: String(localized: "About \(StatsFormat.duration(plays.totalSeconds / Double(max(days.count, 1)))) a day")
            )

            // Three narrow lists side by side: the time goes under each title, beside the artist.
            HStack(alignment: .top, spacing: 12) {
                RankedCard(title: words.top) {
                    ForEach(Array(plays.top.enumerated()), id: \.element.id) { index, item in
                        RankedRow(
                            rank: index + 1,
                            title: item.title,
                            subtitle: item.subtitle,
                            value: StatsFormat.duration(item.value),
                            fraction: fraction(item, in: plays.top),
                            compact: true
                        )
                    }
                }
                RankedCard(title: words.creators) {
                    ForEach(Array(plays.topCreators.enumerated()), id: \.element.id) { index, creator in
                        RankedRow(
                            rank: index + 1,
                            title: creator.title,
                            subtitle: StatsFormat.plays(creator.count),
                            value: StatsFormat.duration(creator.value),
                            fraction: fraction(creator, in: plays.topCreators),
                            compact: true
                        )
                    }
                }
                RankedCard(title: String(localized: "Top apps")) {
                    if plays.topApps.isEmpty {
                        Text(words.noApp)
                            .font(.app(size: 12.5))
                            .foregroundStyle(AppPalette.secondaryText)
                    }
                    ForEach(Array(plays.topApps.enumerated()), id: \.element.id) { index, app in
                        let info = apps[app.id] ?? ListeningApp.named(app.id)
                        RankedRow(
                            rank: index + 1,
                            title: info.name,
                            subtitle: StatsFormat.plays(app.count),
                            value: StatsFormat.duration(app.value),
                            fraction: fraction(app, in: plays.topApps),
                            compact: true,
                            icon: { ListeningAppIcon(image: info.icon) }
                        )
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Footnote(words.footnote)
        }
    }

    @ViewBuilder
    private func topAppTile(_ words: PlaysWording) -> some View {
        if let top = plays.topApps.first {
            let info = apps[top.id] ?? ListeningApp.named(top.id)
            StatsTile(
                label: String(localized: "Top app"),
                symbol: "play.circle",
                value: info.name,
                caption: words.appTime(StatsFormat.duration(top.value)),
                icon: info.icon
            )
        } else {
            StatsTile(
                label: String(localized: "Top app"),
                symbol: "play.circle",
                value: "–",
                caption: String(localized: "No app known yet")
            )
        }
    }

    private func fraction(_ item: RankedItem, in items: [RankedItem]) -> Double {
        let top = items.map(\.value).max() ?? 0
        return top > 0 ? item.value / top : 0
    }
}

// MARK: - Usage

private struct UsageContent: View {
    let summary: StatsSummary
    let range: StatsRange

    var body: some View {
        HStack(spacing: 12) {
            StatsTile(
                label: String(localized: "Notch opens"),
                symbol: "cursorarrow.rays",
                value: summary.totalOpens.formatted(),
                caption: range.caption
            )
            StatsTile(
                label: String(localized: "Files shelved"),
                symbol: "tray.and.arrow.down",
                value: summary.shelved.formatted(),
                caption: range.caption
            )
            StatsTile(
                label: String(localized: "AirDropped"),
                symbol: "dot.radiowaves.left.and.right",
                value: summary.airDropped.formatted(),
                caption: range.caption
            )
        }
        .fixedSize(horizontal: false, vertical: true)

        DailyBarCard(
            title: String(localized: "Notch opens per day"),
            days: summary.days,
            values: summary.opensPerDay.map(Double.init),
            range: range,
            minimumTop: 4,
            axisName: String(localized: "Opens"),
            valueText: { StatsFormat.opens(Int($0.rounded())) },
            detail: String(localized: "About \(Self.average(summary.totalOpens, over: summary.days.count)) a day"),
            emptyText: String(localized: "The notch hasn't opened yet in this time.")
        )

        RankedCard(title: String(localized: "Most-used modules")) {
            if summary.moduleUses.isEmpty {
                Text("No modules used yet. They show up here once the notch opens with them.")
                    .font(.app(size: 12.5))
                    .foregroundStyle(AppPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                let top = summary.moduleUses.map(\.value).max() ?? 0
                ForEach(Array(summary.moduleUses.enumerated()), id: \.element.id) { index, module in
                    RankedRow(
                        rank: index + 1,
                        title: StatsFormat.moduleName(module.id),
                        subtitle: nil,
                        value: StatsFormat.times(module.count),
                        fraction: top > 0 ? module.value / top : 0,
                        icon: { SymbolIcon(symbol: StatsFormat.moduleSymbol(module.id)) }
                    )
                }
            }
        }
    }

    private static func average(_ total: Int, over days: Int) -> String {
        let value = Double(total) / Double(max(days, 1))
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 0...1 : 0...0)))
    }
}

// MARK: - AI usage

/// Tokens per day and the top models over the page's range, from the token history AI Usage keeps.
/// The history catches up while this is on screen.
private struct AIUsageContent: View {
    let usage: UsageCenter
    let range: StatsRange
    @State private var days: [DailyUsage] = []
    @State private var models: [ModelUsage] = []

    var body: some View {
        // Reading the totals here means the page reloads whenever the history grows.
        let key = AIUsageKey(days: range.days, revision: usage.historyRevision, accounts: usage.shownAccounts.map(\.id))
        VStack(alignment: .leading, spacing: 12) {
            DailyBarCard(
                title: String(localized: "Tokens per day"),
                days: days.map(\.day),
                values: days.map { Double($0.tokens) },
                range: range,
                minimumTop: 1_000_000,
                axisName: String(localized: "Tokens"),
                valueText: { StatsFormat.tokens(Int64($0)) },
                axisText: { StatsFormat.tokens(Int64($0)) },
                detail: total,
                emptyText: String(localized: "No AI usage yet in this time.")
            )

            if !models.isEmpty {
                RankedCard(title: String(localized: "Top models")) {
                    let top = models.first?.tokens ?? 0
                    ForEach(Array(models.prefix(5).enumerated()), id: \.element.id) { index, model in
                        RankedRow(
                            rank: index + 1,
                            title: model.name,
                            subtitle: nil,
                            value: "\(StatsFormat.tokens(model.tokens)) · \(StatsFormat.dollars(model.cost))",
                            fraction: top > 0 ? Double(model.tokens) / Double(top) : 0
                        )
                    }
                }
            }

            Footnote(footnote)
        }
        .task(id: key) {
            async let loadedDays = usage.daily(days: range.days)
            async let loadedModels = usage.models(days: range.days)
            let (newDays, newModels) = await (loadedDays, loadedModels)
            guard !Task.isCancelled else { return }
            days = newDays
            models = newModels
        }
        .onAppear { usage.viewShown() }
        .onDisappear { usage.viewHidden() }
    }

    /// "1.2B tokens · ≈ $313 API value".
    private var total: String {
        let tokens = StatsFormat.tokens(days.reduce(0) { $0 + $1.tokens })
        let money = StatsFormat.dollars(days.reduce(0) { $0 + $1.cost })
        let paysPerUse = !usage.shownAccounts.isEmpty && usage.shownAccounts.allSatisfy { $0.billing == .apiKey }
        return paysPerUse
            ? String(localized: "\(tokens) tokens · \(money) cost")
            : String(localized: "\(tokens) tokens · ≈ \(money) API value")
    }

    private var footnote: String {
        let who = usage.selectedAccount.map { EmailPrivacy.masked($0.name) } ?? String(localized: "all accounts")
        let source = String(localized: "Shows \(who), read from your AI tools' own files on this Mac. API value is what the tokens would cost pay-per-use; plan accounts don't pay it.")
        guard let progress = usage.firstReadProgress else { return source }
        let done = progress.formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "Reading your AI history for the first time: \(done). \(source)")
    }
}

private struct AIUsageKey: Equatable {
    let days: Int
    let revision: Int
    let accounts: [String]
}

// MARK: - App health

private struct HealthContent: View {
    let samples: [HealthSample]
    let range: StatsRange
    let helperPID: () -> pid_t?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                LiveHealth(helperPID: helperPID)
                AppPalette.hairline.frame(height: 1)
                MemoryHistory(samples: samples, range: range)
                    .padding(AppMetrics.cardInset)
            }
            .glassPanel()
            Footnote(String(localized: "Memory includes the music helper and matches Activity Monitor. The 50 MB limit is for the background, with this window closed. CPU near 0% means it's resting. The chart uses readings saved now and then when the notch opens."))
        }
    }
}

/// Memory and CPU right now, read once a second while this page is on screen. The loop belongs
/// to `.task`, so it stops as soon as the page goes away.
private struct LiveHealth: View {
    let helperPID: () -> pid_t?
    @State private var latest: HealthSample?
    /// The window is on screen (not minimised, hidden or covered): only then does the read-out tick.
    @State private var isVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = latest?.totalFootprintBytes ?? 0
        let budgetFraction = Double(total) / Double(StatsFormat.idleBudgetBytes)
        let memoryText = latest.map { StatsFormat.megabytes($0.totalFootprintBytes) } ?? "–"
        let cpuText = latest.map { StatsFormat.percent($0.cpuPercent) } ?? "–"
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                TileHeading(label: String(localized: "Memory now"), symbol: "memorychip")
                Text(memoryText)
                    .font(.app(size: 34, weight: .bold))
                    .kerning(-0.8)
                    .monospacedDigit()
                    .motionContentTransition(.numericText())
                    .padding(.top, 14)
                BudgetMeter(fraction: budgetFraction)
                    .padding(.top, 12)
                Text(caption(total: total))
                    .font(.app(size: 12))
                    .foregroundStyle(AppPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            .padding(.horizontal, AppMetrics.cardInset)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Memory now"))
            .accessibilityValue(Text(latest.map { "\(StatsFormat.megabytes($0.totalFootprintBytes)). \(caption(total: total))" } ?? ""))

            AppPalette.hairline.frame(width: 1)

            VStack(alignment: .leading, spacing: 0) {
                TileHeading(label: String(localized: "CPU now"), symbol: "cpu")
                Text(cpuText)
                    .font(.app(size: 34, weight: .bold))
                    .kerning(-0.8)
                    .monospacedDigit()
                    .motionContentTransition(.numericText())
                    .padding(.top, 14)
                Text("of one processor core, over the last second")
                    .font(.app(size: 12))
                    .foregroundStyle(AppPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            .padding(.horizontal, AppMetrics.cardInset)
            .padding(.vertical, 18)
            .frame(width: 230, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("CPU now"))
            .accessibilityValue(Text(latest.map { StatsFormat.percent($0.cpuPercent) } ?? ""))
        }
        .fixedSize(horizontal: false, vertical: true)
        // Animates when a shown number changes, not on every reading (each one has a new time).
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: [memoryText, cpuText])
        .task(id: isVisible) {
            guard isVisible else { return }
            var sampler = HealthSampler(interval: 0)
            // The first reading averages CPU since launch: it only sets the baseline.
            var isFirst = true
            while !Task.isCancelled {
                let sample = sampler.sample(now: .now, helperPID: helperPID())
                if isFirst {
                    isFirst = false
                    if latest == nil { latest = sample.map { HealthSample(date: $0.date, footprintBytes: $0.footprintBytes, helperFootprintBytes: $0.helperFootprintBytes, cpuPercent: 0) } }
                } else {
                    latest = sample
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        // Minimised, hidden (⌘H) or covered: the window's still there, but nobody sees the numbers.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            // Only the app window: Sparkle's update window or others would stop (or restart) the readings.
            guard let window = note.object as? NSWindow, window.frameAutosaveName == "AppWindow" else { return }
            let visible = window.occlusionState.contains(.visible)
            if visible != isVisible { isVisible = visible }
        }
    }

    private func caption(total: UInt64) -> String {
        guard let latest else { return String(localized: "Reading…") }
        let budget = StatsFormat.megabytes(StatsFormat.idleBudgetBytes)
        let parts = latest.helperFootprintBytes > 0
            ? String(localized: "App \(StatsFormat.megabytes(latest.footprintBytes)), Now Playing helper \(StatsFormat.megabytes(latest.helperFootprintBytes)).")
            : ""
        let budgetLine = total > StatsFormat.idleBudgetBytes
            ? String(localized: "Above the \(budget) background limit. That limit is for when this window is closed; with it open, a bit more is normal.")
            : String(localized: "Under the \(budget) background limit.")
        return parts.isEmpty ? budgetLine : "\(parts) \(budgetLine)"
    }
}

/// A slim white-on-grey bar: how much of the idle memory budget is used.
private struct BudgetMeter: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AppPalette.rail)
                Capsule()
                    .fill(AppPalette.ink)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// The stored samples as a line, with a dashed rule at the idle budget.
private struct MemoryHistory: View {
    let samples: [HealthSample]
    let range: StatsRange
    @State private var selectedDate: Date?

    private var budgetMB: Double { Double(StatsFormat.idleBudgetBytes) / 1_048_576 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ChartHeading(title: String(localized: "Memory over time"), detail: detail)
            if samples.isEmpty {
                Text("No history yet. It builds up as you open the notch.")
                    .font(.app(size: 12.5))
                    .foregroundStyle(AppPalette.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            } else {
                chart
            }
        }
    }

    private var chart: some View {
        let highest = samples.map { Double($0.totalFootprintBytes) / 1_048_576 }.max() ?? 0
        let selected = selectedSample
        return Chart {
            ForEach(samples, id: \.date) { sample in
                LineMark(
                    x: .value("Time", sample.date),
                    y: .value("Memory", Double(sample.totalFootprintBytes) / 1_048_576)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(AppPalette.ink.opacity(0.85))
            }
            RuleMark(y: .value("Background limit", budgetMB))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(AppPalette.secondaryText)
                .annotation(position: .top, alignment: .leading, spacing: 3) {
                    Text("Background limit")
                        .font(.app(size: 10.5, weight: .semibold))
                        .foregroundStyle(AppPalette.secondaryText)
                }
            if let point = selected ?? samples.last {
                PointMark(
                    x: .value("Time", point.date),
                    y: .value("Memory", Double(point.totalFootprintBytes) / 1_048_576)
                )
                .symbolSize(36)
                .foregroundStyle(AppPalette.ink)
            }
            if let selected {
                RuleMark(x: .value("Time", selected.date))
                    .foregroundStyle(AppPalette.hairlineStrong)
            }
        }
        .chartYScale(domain: 0...max(budgetMB * 1.2, highest * 1.15))
        .chartXSelection(value: $selectedDate)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(AppPalette.hairline)
                AxisValueLabel().font(.app(size: 10.5)).foregroundStyle(AppPalette.secondaryText)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: range == .week
                    ? .dateTime.weekday(.abbreviated)
                    : .dateTime.month(.abbreviated).day())
                    .font(.app(size: 10.5))
                    .foregroundStyle(AppPalette.secondaryText)
            }
        }
        .frame(height: 150)
        .accessibilityLabel(Text("Memory over time"))
        .accessibilityValue(Text(accessibilitySummary))
    }

    private var selectedSample: HealthSample? {
        guard let selectedDate else { return nil }
        return samples.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    private var detail: String? {
        if let sample = selectedSample {
            let when = sample.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
            return "\(when) · \(StatsFormat.megabytes(sample.totalFootprintBytes))"
        }
        guard let last = samples.last else { return nil }
        let when = last.date.formatted(.relative(presentation: .named))
        return String(localized: "Last saved \(when) · \(StatsFormat.megabytes(last.totalFootprintBytes))")
    }

    private var accessibilitySummary: String {
        let values = samples.map(\.totalFootprintBytes)
        guard let low = values.min(), let high = values.max(), let last = values.last else { return "" }
        let count = samples.count == 1 ? String(localized: "1 sample") : String(localized: "\(samples.count) samples")
        return String(localized: "\(count), between \(StatsFormat.megabytes(low)) and \(StatsFormat.megabytes(high)), latest \(StatsFormat.megabytes(last)). The idle budget is \(StatsFormat.megabytes(StatsFormat.idleBudgetBytes)).")
    }
}

// MARK: - Bar chart

/// A glass card with a title and one bar per day; the newest (today) is full white. Hovering a
/// bar shows its day and value in the title row.
private struct DailyBarCard: View {
    let title: String
    let days: [Date]
    /// In the unit shown on the y axis, aligned with `days`.
    let values: [Double]
    let range: StatsRange
    /// The y axis goes at least this high, so a quiet week doesn't look like a busy one.
    let minimumTop: Double
    let axisName: String
    let valueText: (Double) -> String
    /// Shorter text for the y axis ("20M"), when the numbers are big; otherwise the axis picks its own.
    var axisText: ((Double) -> String)?
    var detail: String?
    var emptyText: String?

    @State private var selectedKey: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ChartHeading(title: title, detail: selectedDetail ?? detail)
            chart
                .overlay {
                    if let emptyText, values.allSatisfy({ $0 == 0 }) {
                        Text(emptyText)
                            .font(.app(size: 12.5))
                            .foregroundStyle(AppPalette.secondaryText)
                    }
                }
        }
        .padding(AppMetrics.cardInset)
        .glassPanel()
    }

    private var points: [DayPoint] {
        zip(days.indices, zip(days, values)).map { index, pair in
            DayPoint(key: String(index), date: pair.0, value: pair.1, isToday: index == days.count - 1)
        }
    }

    private var chart: some View {
        let points = points
        let top = max(values.max() ?? 0, minimumTop)
        return Chart(points) { point in
            BarMark(
                x: .value("Day", point.key),
                y: .value(axisName, point.value)
            )
            .cornerRadius(3)
            .foregroundStyle(AppPalette.ink.opacity(isHighlighted(point) ? 1 : 0.8))
        }
        .chartYScale(domain: 0...top * 1.05)
        .chartXSelection(value: $selectedKey)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(AppPalette.hairline)
                if let axisText, let number = value.as(Double.self) {
                    AxisValueLabel { Text(axisText(number)) }.font(.app(size: 10.5)).foregroundStyle(AppPalette.secondaryText)
                } else {
                    AxisValueLabel().font(.app(size: 10.5)).foregroundStyle(AppPalette.secondaryText)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: labelledKeys(points)) { value in
                AxisValueLabel {
                    if let key = value.as(String.self), let point = points.first(where: { $0.key == key }) {
                        Text(label(for: point))
                    }
                }
                .font(.app(size: 10.5))
                .foregroundStyle(AppPalette.secondaryText)
            }
        }
        .frame(height: 150)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(detail ?? ""))
        .accessibilityChartDescriptor(DailyChartDescriptor(
            title: title,
            axisName: axisName,
            points: points.map { (label: $0.date.formatted(.dateTime.weekday(.wide).month(.wide).day()), value: $0.value) },
            valueText: valueText
        ))
    }

    private func isHighlighted(_ point: DayPoint) -> Bool {
        if let selectedKey { return point.key == selectedKey }
        return point.isToday
    }

    /// Today and every `labelStride`-th day before it.
    private func labelledKeys(_ points: [DayPoint]) -> [String] {
        let stride = range.labelStride
        return points.indices.filter { (points.count - 1 - $0) % stride == 0 }.map { points[$0].key }
    }

    private func label(for point: DayPoint) -> String {
        if point.isToday && range == .week { return String(localized: "Today") }
        return range == .week
            ? point.date.formatted(.dateTime.weekday(.abbreviated))
            : point.date.formatted(.dateTime.month(.abbreviated).day())
    }

    private var selectedDetail: String? {
        guard let selectedKey, let point = points.first(where: { $0.key == selectedKey }) else { return nil }
        return "\(point.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) · \(valueText(point.value))"
    }
}

private struct DayPoint: Identifiable {
    /// The day's position as text: the x axis is one category per day, so bars sit centred on
    /// their labels.
    let key: String
    let date: Date
    let value: Double
    let isToday: Bool
    var id: String { key }
}

/// Lets VoiceOver users explore the bars, and play them as an audio graph.
private struct DailyChartDescriptor: AXChartDescriptorRepresentable {
    let title: String
    let axisName: String
    let points: [(label: String, value: Double)]
    let valueText: (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let top = max(points.map(\.value).max() ?? 0, 1)
        let format = valueText
        let xAxis = AXCategoricalDataAxisDescriptor(
            title: String(localized: "Day"),
            categoryOrder: points.map(\.label)
        )
        let yAxis = AXNumericDataAxisDescriptor(
            title: axisName,
            range: 0...top,
            gridlinePositions: []
        ) { format($0) }
        let series = AXDataSeriesDescriptor(
            name: title,
            isContinuous: false,
            dataPoints: points.map { AXDataPoint(x: $0.label, y: $0.value) }
        )
        return AXChartDescriptor(title: title, summary: nil, xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }
}

// MARK: - Building blocks

/// A small all-caps header over a group of cards, with an optional control on the right.
private struct StatsSection<Accessory: View, Content: View>: View {
    let title: String
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SectionLabel(title: title)
                    .padding(.leading, AppMetrics.cardInset)
                Spacer(minLength: 12)
                accessory
            }
            .frame(minHeight: 30)
            VStack(alignment: .leading, spacing: 12) {
                content
            }
        }
    }
}

extension StatsSection where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

/// A chart card's title, with a grey detail (an average, or the hovered day) on the right.
private struct ChartHeading: View {
    let title: String
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.app(size: 13.5, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.app(size: 12))
                    .foregroundStyle(AppPalette.secondaryText)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }
}

/// A big number with a label above and a grey caption below, like the tiles on Overview.
private struct StatsTile: View {
    let label: String
    let symbol: String
    let value: String
    let caption: String
    /// An app's own icon beside the value (the only colour on the page, like file previews).
    var icon: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TileHeading(label: label, symbol: symbol)
            HStack(spacing: 10) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .grayscale(1)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                }
                Text(value)
                    .font(.app(size: 34, weight: .bold))
                    .kerning(-0.8)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .motionContentTransition(.numericText())
            }
            .padding(.top, 14)
            Text(caption)
                .font(.app(size: 12))
                .foregroundStyle(AppPalette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.top, 1)
        }
        .padding(.horizontal, AppMetrics.cardInset)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(label): \(value) \(caption)"))
    }
}

private struct TileHeading: View {
    let label: String
    let symbol: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.app(size: 11, weight: .semibold))
                .accessibilityHidden(true)
            Text(label)
                .font(.app(size: 12, weight: .semibold))
        }
        .foregroundStyle(AppPalette.secondaryText)
    }
}

/// A glass card with a title over ranked rows.
private struct RankedCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.app(size: 13.5, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) {
                content
            }
        }
        .padding(AppMetrics.cardInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel()
        .accessibilityElement(children: .contain)
    }
}

/// One entry in a top list: rank, optional icon, title and grey subtitle, the figure on the right,
/// and a thin bar underneath as long as its share of the top entry.
private struct RankedRow<Icon: View>: View {
    let rank: Int
    let title: String
    let subtitle: String?
    let value: String
    /// 0…1, compared with the first entry.
    let fraction: Double
    /// For narrow lists: the figure goes after the subtitle ("Artist · 4 min") so the title keeps the width.
    var compact = false
    @ViewBuilder var icon: () -> Icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(rank.formatted())
                .font(.app(size: 12, weight: .semibold))
                .foregroundStyle(AppPalette.tertiaryText)
                .monospacedDigit()
                .frame(width: 14, alignment: .trailing)
                .padding(.top, 1)
            icon()
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.app(size: 13.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if compact {
                            Text(subtitle.map { "\($0) · \(value)" } ?? value)
                                .font(.app(size: 12))
                                .foregroundStyle(AppPalette.secondaryText)
                                .monospacedDigit()
                                .lineLimit(1)
                        } else if let subtitle {
                            Text(subtitle)
                                .font(.app(size: 12))
                                .foregroundStyle(AppPalette.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    if !compact {
                        Spacer(minLength: 6)
                        Text(value)
                            .font(.app(size: 12.5, weight: .medium))
                            .foregroundStyle(AppPalette.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(AppPalette.hover)
                        Capsule()
                            .fill(AppPalette.ink.opacity(0.85))
                            .frame(width: max(proxy.size.width * min(max(fraction, 0), 1), 3))
                    }
                }
                .frame(height: 3)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fraction)
            }
        }
        // Long titles are cut off: the whole thing on hover.
        .help(Text(subtitle.map { "\(title)\n\($0)" } ?? title))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(subtitle.map { "\(rank). \(title), \($0)" } ?? "\(rank). \(title)"))
        .accessibilityValue(Text(value))
    }
}

extension RankedRow where Icon == EmptyView {
    init(rank: Int, title: String, subtitle: String?, value: String, fraction: Double, compact: Bool = false) {
        self.init(rank: rank, title: title, subtitle: subtitle, value: value, fraction: fraction, compact: compact) { EmptyView() }
    }
}

/// An app's icon, or a plain app symbol when the app isn't installed any more.
private struct ListeningAppIcon: View {
    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .grayscale(1)
            } else {
                Image(systemName: "app")
                    .font(.app(size: 14, weight: .semibold))
                    .foregroundStyle(AppPalette.secondaryText)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// A module's symbol in a small rounded square, like the cards on Modules.
private struct SymbolIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.app(size: 11, weight: .semibold))
            .frame(width: 24, height: 24)
            .background(AppPalette.selection, in: .rect(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A grey note under a section's cards, lined up with the text inside them.
private struct Footnote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.app(size: 12.5))
            .foregroundStyle(AppPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, AppMetrics.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A calm line where a section has nothing to show yet.
private struct EmptyCard: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.app(size: 13, weight: .semibold))
                .foregroundStyle(AppPalette.secondaryText)
                .frame(width: 30, height: 30)
                .background(AppPalette.selection, in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            Text(text)
                .font(.app(size: 13.5))
                .foregroundStyle(AppPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppMetrics.cardInset)
        .padding(.vertical, 22)
        .glassPanel()
    }
}

// MARK: - Names and numbers

/// An app's name and icon, looked up from its bundle ID. Falls back to the bundle ID.
private struct ListeningApp {
    let name: String
    let icon: NSImage?

    @MainActor
    static func resolve(_ bundleID: String) -> ListeningApp {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return named(bundleID)
        }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        return ListeningApp(name: name, icon: NSWorkspace.shared.icon(forFile: url.path))
    }

    /// Without the app on this Mac (uninstalled, or not looked up yet): its usual name, never the bundle ID
    /// ("com.spotify.client"), which means nothing to people.
    static func named(_ bundleID: String) -> ListeningApp {
        ListeningApp(name: knownNames[bundleID] ?? readableName(bundleID), icon: nil)
    }

    private static let knownNames: [String: String] = [
        "com.spotify.client": "Spotify", "com.apple.Music": "Music", "com.apple.podcasts": "Podcasts",
        "com.apple.iBooksX": "Books", "com.apple.TV": "TV", "com.apple.QuickTimePlayerX": "QuickTime Player",
        "com.apple.Safari": "Safari", "com.google.Chrome": "Google Chrome", "org.mozilla.firefox": "Firefox",
        "company.thebrowser.Browser": "Arc", "com.microsoft.edgemac": "Microsoft Edge", "com.brave.Browser": "Brave",
        "com.colliderli.iina": "IINA", "org.videolan.vlc": "VLC", "com.tidal.desktop": "TIDAL",
        "com.deezer.deezer-desktop": "Deezer", "com.amazon.music": "Amazon Music",
    ]

    /// "com.example.coolPlayer" → "Cool Player": the last part of the ID, in words.
    private static func readableName(_ bundleID: String) -> String {
        let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        var words = ""
        for character in last {
            if character.isUppercase, let previous = words.last, previous.isLowercase { words.append(" ") }
            words.append(character == "-" || character == "_" ? " " : character)
        }
        guard let first = words.first else { return bundleID }
        return first.uppercased() + words.dropFirst()
    }
}

enum StatsFormat {
    /// The idle memory budget (ADR-0006), in the same MB (MiB) the memory check uses.
    static let idleBudgetBytes: UInt64 = 50 * 1_048_576

    /// "4 h 12 min", "35 min", "Under 1 min".
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes == 0 {
            return seconds > 0 ? String(localized: "Under 1 min") : String(localized: "0 min")
        }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return String(localized: "\(rest) min") }
        if rest == 0 { return String(localized: "\(hours) h") }
        return String(localized: "\(hours) h \(rest) min")
    }

    /// "1.2B", "340M", "52K".
    static func tokens(_ count: Int64) -> String {
        count.formatted(.number.notation(.compactName))
    }

    /// "$313", or "$4.20" while it's small.
    static func dollars(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(value < 10 ? 2 : 0)))
    }

    static func megabytes(_ bytes: UInt64) -> String {
        let value = Double(bytes) / 1_048_576
        return String(localized: "\(value.formatted(.number.precision(.fractionLength(value < 100 ? 1 : 0)))) MB")
    }

    static func percent(_ value: Double) -> String {
        String(localized: "\(value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))))%")
    }

    static func plays(_ count: Int) -> String {
        count == 1 ? String(localized: "1 play") : String(localized: "\(count) plays")
    }

    static func opens(_ count: Int) -> String {
        count == 1 ? String(localized: "1 open") : String(localized: "\(count) opens")
    }

    static func times(_ count: Int) -> String {
        count == 1 ? String(localized: "1 time") : String(localized: "\(count) times")
    }

    static func moduleName(_ id: String) -> String {
        switch id {
        case "nowPlaying": String(localized: "Now Playing")
        case "shelf": String(localized: "Shelf")
        case "agents": String(localized: "Agents")
        case "aiUsage": String(localized: "AI Usage")
        case "timer": String(localized: "Timer")
        case "keepAwake": String(localized: "Keep Awake")
        case "notes": String(localized: "Notes")
        case "calendar": String(localized: "Calendar")
        default: id
        }
    }

    static func moduleSymbol(_ id: String) -> String {
        switch id {
        case "nowPlaying": "music.note"
        case "shelf": "tray"
        case "agents": "sparkles"
        case "aiUsage": "gauge.with.dots.needle.50percent"
        case "timer": "timer"
        case "keepAwake": "cup.and.heat.waves"
        case "notes": "note.text"
        case "calendar": "calendar"
        default: "square.grid.2x2"
        }
    }
}
