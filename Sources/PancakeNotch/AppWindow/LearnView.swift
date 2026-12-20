import AgentsCore
import Learn
import ModuleAgents
import ModuleNowPlaying
import ModulePower
import ModuleShelf
import ModuleKeepAwake
import ModuleNotes
import ModuleCalendar
import ModuleTimer
import TimerCore
import NotchCore
import SwiftUI

/// Hands-on lessons: pick one, then do each step in the practice notch. Steps tick themselves when
/// the lesson notices you did them (ADR-0031). Nothing here touches the real notch or Shelf.
struct LearnView: View {
    let context: AppContext
    @Binding var lesson: LessonID

    private var progress: LearnProgress { context.progress }

    var body: some View {
        AppPage(
            title: String(localized: "Learn"),
            subtitle: String(localized: "Short lessons you do with your own hands, in a practice notch.")
        ) {
            // Three to a row, so the cards stay wide enough to read.
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(Array(stride(from: 0, to: Lesson.all.count, by: 3)), id: \.self) { first in
                    GridRow {
                        ForEach(Lesson.all[first..<min(first + 3, Lesson.all.count)]) { item in
                            LessonCard(lesson: item, isSelected: item.id == lesson, isDone: progress.isDone(item.id)) {
                                lesson = item.id
                            }
                        }
                    }
                }
            }

            LessonPlayer(
                lesson: Lesson.lesson(lesson),
                behavior: context.preferences.notchBehavior,
                shortcuts: context.shortcuts,
                arrangement: context.arrangement,
                nextLesson: nextLesson,
                onFinish: { progress.markDone(lesson) },
                onNext: { if let next = nextLesson { lesson = next.id } }
            )
            .id(lesson)
        }
    }

    /// The first unfinished lesson after this one, for the "Next lesson" button.
    private var nextLesson: Lesson? {
        let all = Lesson.all
        guard let index = all.firstIndex(where: { $0.id == lesson }) else { return nil }
        return all[(index + 1)...].first { !progress.isDone($0.id) } ?? all[..<index].first { !progress.isDone($0.id) }
    }
}

/// A lesson to pick: its symbol, name, what it covers and whether it's done.
private struct LessonCard: View {
    let lesson: Lesson
    let isSelected: Bool
    let isDone: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: lesson.symbol)
                    .font(.app(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(AppPalette.selection, in: .rect(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(lesson.title)
                        .font(.app(size: 15, weight: .bold))
                    Text(lesson.summary)
                        .font(.app(size: 12.5))
                        .foregroundStyle(AppPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    // Picking a finished lesson starts it from the top: say so instead of just "Done".
                    Text(isDone ? String(localized: "Done · Practice again") : String(localized: "\(lesson.steps.count) steps"))
                        .font(.app(size: 11.5, weight: .semibold))
                        .foregroundStyle(isDone ? AppPalette.primaryText : AppPalette.secondaryText)
                        .padding(.top, 6)
                }
                Spacer(minLength: 8)
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.app(size: 17))
                        .accessibilityHidden(true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isSelected ? AppPalette.selection : isHovered ? AppPalette.hover : .clear, in: shape)
            .glassPanel()
            .overlay {
                if isSelected { shape.strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(Text("Shows this lesson below."))
    }
}

/// One lesson being done: the practice notch on top (for the Shelf, with practice files to drag on
/// and a box to drag items out to), the steps below it. Used on Learn and in the welcome.
struct LessonPlayer: View {
    let lesson: Lesson
    let behavior: NotchBehavior
    let shortcuts: ShortcutController
    /// The user's module order and navigation, so the practice notch moves between modules like theirs.
    var arrangement: ModuleArrangement?
    var nextLesson: Lesson?
    var onFinish: () -> Void = {}
    var onNext: () -> Void = {}
    @State private var runner: LessonRunner
    @State private var practice: PracticeShelf?
    /// The pretend player (the Now Playing lesson), next to a practice Shelf to switch to.
    @State private var nowPlaying: PracticeNowPlaying?
    /// Pretend agent threads (the Agents lesson) or accounts (the AI Usage lesson), on their own.
    @State private var agents: AgentsModule?
    @State private var usage: AIUsageModule?
    /// A practice timer and stopwatch (the Timer lesson).
    @State private var timer: TimerModule?
    /// A practice Keep Awake that holds nothing (the Keep Awake lesson).
    @State private var keepAwake: KeepAwakeModule?
    /// A practice battery at 76% (the Power lesson): nothing real is read.
    @State private var power: PowerModule?
    /// Practice notes kept in memory (the Notes lesson).
    @State private var notes: NotesModule?
    /// A practice calendar with made-up events (the Calendar lesson).
    @State private var calendar: CalendarModule?
    @State private var practiceFiles: [URL] = []
    @State private var shortcutHint: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        lesson: Lesson,
        behavior: NotchBehavior,
        shortcuts: ShortcutController,
        arrangement: ModuleArrangement? = nil,
        nextLesson: Lesson? = nil,
        onFinish: @escaping () -> Void = {},
        onNext: @escaping () -> Void = {}
    ) {
        self.lesson = lesson
        self.behavior = behavior
        self.shortcuts = shortcuts
        self.arrangement = arrangement
        self.nextLesson = nextLesson
        self.onFinish = onFinish
        self.onNext = onNext
        _runner = State(initialValue: LessonRunner(lesson: lesson))
    }

    private var usesHome: Bool { lesson.id == .home }
    private var usesShelf: Bool { lesson.id == .shelf }
    private var usesNowPlaying: Bool { lesson.id == .nowPlaying }
    private var usesAgents: Bool { lesson.id == .agents }
    private var usesUsage: Bool { lesson.id == .aiUsage }
    private var usesTimer: Bool { lesson.id == .timer }
    private var usesKeepAwake: Bool { lesson.id == .keepAwake }
    private var usesPower: Bool { lesson.id == .power }
    private var usesNotes: Bool { lesson.id == .notes }
    private var usesCalendar: Bool { lesson.id == .calendar }

    /// What the practice notch holds: the pretend player first (Now Playing lesson), then the Shelf;
    /// the Agents and AI Usage lessons have only their own.
    private var practiceModules: [any NotchModule] {
        [nowPlaying?.module as (any NotchModule)?, practice?.module, agents, usage, timer, keepAwake, power, notes, calendar].compactMap { $0 }
    }

    private var hint: String? {
        if usesShelf { return String(localized: "This is a practice Shelf: nothing here touches your real one.") }
        if usesNowPlaying { return String(localized: "A practice player: the songs are made up and silent, and your music isn't touched.") }
        if usesAgents { return String(localized: "Practice agents: they're made up, and your real ones aren't touched.") }
        if usesUsage { return String(localized: "Practice accounts: they're made up, and nothing is read from your Mac.") }
        if usesTimer { return String(localized: "A practice timer: your real timer and stopwatch aren't touched.") }
        if usesKeepAwake { return String(localized: "A practice Keep Awake: it doesn't keep your Mac awake.") }
        if usesPower { return String(localized: "A practice battery: it doesn't read your Mac.") }
        if usesCalendar { return String(localized: "A practice calendar: the events are made up, your calendars aren't read, and Join opens nothing.") }
        if usesNotes { return String(localized: "Practice notes: they're made up, and your real notes aren't touched.") }
        if usesHome { return String(localized: "A practice Home with the default widgets: your own Home and modules aren't touched.") }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            NotchStage(
                behavior: behavior,
                arrangement: stageArrangement,
                modules: practiceModules,
                homeLayout: Self.practiceHomeLayout(for: lesson.id),
                activeHint: hint,
                onStateChange: notchChanged,
                onHomeEvent: homeChanged,
                badge: .practice
            )
            .background(Color.black)

            if usesShelf, practice != nil {
                AppPalette.hairline.frame(height: 1)
                PracticeTray(files: practiceFiles)
            }

            AppPalette.hairline.frame(height: 1)
            if runner.isFinished {
                finished
            } else {
                steps
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .glassPanel()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: runner.isFinished)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
        .onChange(of: runner.stepIndex) { stepChanged() }
        .onChange(of: calendar?.center.joined) { stepChanged() }
        .onChange(of: shortcuts.shortcut != nil) { stepChanged() }
        .onChange(of: runner.justTicked) { _, ticked in
            guard let ticked, let step = lesson.steps.first(where: { $0.id == ticked }) else { return }
            AccessibilityNotification.Announcement(String(localized: "Done: \(step.title)")).post()
        }
    }

    // MARK: Steps

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionLabel(title: String(localized: "Step \(min(runner.stepIndex + 1, lesson.steps.count)) of \(lesson.steps.count)"))
                Spacer(minLength: 8)
                Button(String(localized: "Back"), action: runner.back)
                    .disabled(runner.stepIndex == 0)
                Button(String(localized: "Skip Step"), action: skip)
                    .accessibilityHint(Text("Moves on without doing this step."))
                // Ticks the step by hand: drags and hovers need a pointer, this doesn't. The shortcut
                // step has its own recorder.
                if lesson.steps.indices.contains(runner.stepIndex), case let current = lesson.steps[runner.stepIndex],
                   current.signal != .shortcutSet {
                    Button(String(localized: "Mark as Done")) { runner.receive(current.signal) }
                        .accessibilityHint(Text("Ticks this step off, as if you'd done it."))
                }
            }
            .padding(.bottom, 12)
            ForEach(Array(lesson.steps.enumerated()), id: \.element.id) { index, step in
                StepRow(
                    step: step,
                    number: index + 1,
                    status: status(of: step, at: index),
                    // The shortcut step is done by setting one, with its recorder.
                    markDone: step.signal == .shortcutSet ? nil : { runner.receive(step.signal) }
                ) {
                    if step.signal == .shortcutSet, index == runner.stepIndex {
                        HStack(spacing: 10) {
                            ShortcutRecorder(controller: shortcuts, hint: $shortcutHint)
                            if let shortcutHint {
                                Text(shortcutHint)
                                    .font(.app(size: 12))
                                    .foregroundStyle(AppPalette.secondaryText)
                            }
                        }
                        .padding(.top, 8)
                    }
                }
            }
        }
        .padding(AppMetrics.cardInset)
    }

    private func status(of step: LessonStep, at index: Int) -> StepStatus {
        if runner.ticked.contains(step.id) { return .done }
        if runner.skipped.contains(step.id) { return .skipped }
        return index == runner.stepIndex ? .current : .upcoming
    }

    private var finished: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 42, height: 42)
                .background(.white, in: .rect(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(runner.isComplete ? String(localized: "Lesson done") : String(localized: "End of the lesson"))
                    .font(.app(size: 17, weight: .bold))
                Text(runner.isComplete
                    ? String(localized: "Nicely done. You can do it again any time.")
                    : String(localized: "You skipped a step, so this lesson isn't checked off yet. Do it again whenever you like."))
                    .font(.app(size: 12.5))
                    .foregroundStyle(AppPalette.secondaryText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button(String(localized: "Practice Again"), action: restart)
            if let nextLesson {
                Button(String(localized: "Next: \(nextLesson.title)"), action: onNext)
                    .buttonStyle(ProminentPillButtonStyle())
            }
        }
        .padding(AppMetrics.cardInset)
    }

    // MARK: Lesson logic

    private func start() {
        // Only a lesson done without skipping (optional steps aside) gets its checkmark.
        runner.onFinish = { [weak runner] in if runner?.isComplete == true { onFinish() } }
        if practiceModules.isEmpty { makePractice() }
        stepChanged()
    }

    private func stop() {
        runner.onFinish = nil
        practice?.close()
        practice = nil
        nowPlaying?.close()
        nowPlaying = nil
        agents?.center.onPracticeEvent = nil
        agents = nil
        usage?.center.onPracticeEvent = nil
        usage = nil
        timer?.center.onEvent = nil
        timer = nil
        keepAwake?.center.onEvent = nil
        keepAwake = nil
        power = nil
        notes?.store.onEvent = nil
        notes?.onFound = nil
        notes = nil
        calendar?.center.stop()
        calendar = nil
    }

    private func restart() {
        stop()
        runner.restart()
        start()
    }

    /// Lessons whose steps name the house and grid buttons practise with the standard navigation,
    /// even when the person's own notch hides the house behind tabs or the module-name button.
    private var stageArrangement: ModuleArrangement? {
        Self.practiceArrangement(arrangement, for: lesson.id)
    }

    static func practiceArrangement(_ arrangement: ModuleArrangement?, for lesson: LessonID) -> ModuleArrangement? {
        guard lesson == .home || lesson == .power,
              let arrangement, arrangement.navigation != .tabsAndMenu else { return arrangement }
        return ModuleArrangement()
    }

    /// Power's Home step needs its own widget there; the ordinary default layout doesn't use Battery.
    static func practiceHomeLayout(for lesson: LessonID) -> HomeLayout? {
        guard lesson == .power else { return nil }
        return HomeLayout(placements: [
            HomePlacement(kind: .battery, size: .small, slot: HomeSlot(page: 0, column: 0, row: 0)),
        ])
    }

    private func homeChanged(_ event: NotchHomeEvent) {
        switch event {
        case .opened: runner.receive(.homeOpened)
        case .widgetOpened: runner.receive(.homeWidgetOpened)
        case .openedFromLibrary: runner.receive(.libraryModuleOpened)
        }
    }

    /// Fresh pretend threads or accounts each time the lesson starts.
    private func makePractice() {
        if usesHome {
            // A few modules, so Home looks like the real one: a song, the Timer, Keep Awake, the Shelf.
            nowPlaying = PracticeNowPlaying()
            let module = TimerModule.practice()
            let signals = TimerLessonSignals(runner: runner)
            module.center.onEvent = { event in signals.handle(event) }
            timer = module
            keepAwake = KeepAwakeModule.practice()
            practice = PracticeShelf(seeded: true)
            return
        }
        if usesCalendar {
            calendar = CalendarModule.practice()
            return
        }
        if usesNotes {
            let module = NotesModule.practice()
            let runner = runner
            module.store.onEvent = { [weak store = module.store] event in
                switch event {
                case .edited: if store?.notes.contains(where: { !$0.isEmpty && $0.source == .typed }) == true { runner.receive(.noteWritten) }
                case .pinned: runner.receive(.notePinned)
                case .created(.dropped), .created(.file), .created(.shelf): runner.receive(.noteDropped)
                case .deleted: runner.receive(.noteDeleted)
                default: break
                }
            }
            module.onFound = { runner.receive(.noteFound) }
            notes = module
            return
        }
        if usesPower {
            power = PowerModule.practice()
            return
        }
        if usesKeepAwake {
            let module = KeepAwakeModule.practice()
            let runner = runner
            module.center.onEvent = { event in
                switch event {
                case .turnedOn: runner.receive(.keepAwakeTurnedOn)
                case .extended: runner.receive(.keepAwakeExtended)
                case .turnedOff: runner.receive(.keepAwakeTurnedOff)
                }
            }
            keepAwake = module
            return
        }
        if usesTimer {
            let module = TimerModule.practice()
            let signals = TimerLessonSignals(runner: runner)
            module.center.onEvent = { event in signals.handle(event) }
            timer = module
            return
        }
        if usesAgents || usesUsage {
            let signals = AgentsLessonSignals(runner: runner)
            if usesAgents {
                let module = AgentsModule(center: .practice(), peeks: false)
                module.center.onPracticeEvent = { event in signals.handle(event) }
                agents = module
            } else {
                let module = AIUsageModule(center: .practice(), peeks: false)
                module.center.onPracticeEvent = { event in signals.handle(event) }
                usage = module
            }
            return
        }
        if usesNowPlaying {
            let player = PracticeNowPlaying()
            let signals = NowPlayingSignals(runner: runner)
            player.module.onEvent = { event in signals.handle(event) }
            nowPlaying = player
        }
        // The basics lesson shows example items; the Shelf lesson starts empty, for your drops.
        let shelf = PracticeShelf(seeded: !usesShelf)
        let signals = ShelfSignals(runner: runner)
        shelf.module.onEvent = { event in signals.handle(event) }
        practice = shelf
        practiceFiles = usesShelf ? shelf.practiceFiles() : []
    }

    private func skip() {
        runner.skip()
    }

    /// Opening counts however it happened; shrinking and closing only when a click did it, not
    /// the pointer leaving or the Shelf's short "added" moment after a drop.
    private func notchChanged(_ state: NotchState, byClick: Bool) {
        switch state {
        case .expanded: runner.receive(.notchOpened)
        case .compact: if byClick { runner.receive(.notchShrunk) }
        case .closed: if byClick { runner.receive(.notchClosed) }
        }
    }

    /// Makes the current step doable: a shortcut that's already set counts, and Shelf steps that need
    /// items on the practice Shelf (say the first step was skipped) get practice files put on it.
    private func stepChanged() {
        guard let step = runner.currentStep else { return }
        // A quick Join can happen during the pause after ticking the first step.
        if step.signal == .calendarJoined, calendar?.center.joined.isEmpty == false {
            runner.receive(.calendarJoined)
        }
        if step.signal == .shortcutSet, shortcuts.shortcut != nil {
            runner.receive(.shortcutSet)
        }
        // "Play it again" needs a paused song (say the pause step was skipped).
        if step.signal == .musicPlayed, let center = nowPlaying?.module.center, center.track?.isPlaying == true {
            center.send(.pause)
        }
        // Each Agents step needs something to act on (the pretend threads come back when it's gone).
        if let center = agents?.center {
            let doable = switch step.signal {
            case .agentAllowed: center.threads.contains(where: \.canAnswer)
            case .agentOpened: center.threads.contains(where: \.canOpen)
            case .agentsCleared: center.hasFinished
            default: true
            }
            if !doable { center.reset() }
        }
        // "Add half an hour" and "Turn it off" need it on, for 30 minutes (say a step was skipped).
        if let center = keepAwake?.center, step.signal == .keepAwakeExtended || step.signal == .keepAwakeTurnedOff,
           center.session?.end == nil {
            let report = center.onEvent
            center.onEvent = nil
            center.turnOn(.timed(30 * 60))
            center.onEvent = report
        }
        // "Pause it and carry on" and "Stop it" need a timer to act on (say a step was skipped).
        if let center = timer?.center {
            switch step.signal {
            case .timerPausedAndResumed where center.timer.isIdle || center.timer.isDone:
                center.stopTimer()
                center.startTimer(seconds: 30)
            case .timerStopped where center.timer.isIdle:
                center.startTimer(seconds: 10)
            default:
                break
            }
        }
        guard usesShelf, let practice else { return }
        let needed = switch step.signal {
        case .shelfSeveralSelected: 2
        case .shelfItemOpened, .shelfItemClosed, .shelfMenuOpened, .shelfDraggedOut, .shelfCleared: 1
        default: 0
        }
        let store = practice.module.store
        guard store.items.count < needed else { return }
        let missing = practice.practiceFiles().prefix(needed - store.items.count)
        _ = store.add(missing.map { .file($0, owned: false) }, duplicates: .addAgain)
    }
}

private enum StepStatus { case done, skipped, current, upcoming }

/// Turns what happens in the practice player into lesson signals. A class the module's callback holds,
/// so the callback doesn't keep the page alive.
@MainActor
private final class NowPlayingSignals {
    private weak var runner: LessonRunner?

    init(runner: LessonRunner) {
        self.runner = runner
    }

    func handle(_ event: NowPlayingEvent) {
        guard let runner else { return }
        switch event {
        case .paused: runner.receive(.musicPaused)
        case .played: runner.receive(.musicPlayed)
        case .skippedForward, .skippedBack: runner.receive(.musicSkipped)
        case .seeked: runner.receive(.musicSeeked)
        case .shuffleChanged, .repeatChanged: runner.receive(.musicModeChanged)
        case .artworkClicked: runner.receive(.musicArtworkClicked)
        case .switchedAway: runner.receive(.moduleSwitched)
        }
    }
}

/// Turns what happens in the practice timer into lesson signals: a pause counts once it's resumed.
/// A class the center's callback holds, so it doesn't keep the page alive.
@MainActor
private final class TimerLessonSignals {
    private weak var runner: LessonRunner?
    private var paused = false

    init(runner: LessonRunner) {
        self.runner = runner
    }

    func handle(_ event: TimerEvent) {
        guard let runner else { return }
        switch event {
        case .started: runner.receive(.timerStarted)
        case .paused: paused = true
        case .resumed: if paused { runner.receive(.timerPausedAndResumed) }
        case .stopped: runner.receive(.timerStopped)
        case .customStarted: runner.receive(.timerCustomStarted)
        case .lapped: runner.receive(.stopwatchLapped)
        default: break
        }
    }
}

/// Turns what happens in the practice agents and accounts into lesson signals. A class the centers'
/// callbacks hold, so they don't keep the page alive.
@MainActor
private final class AgentsLessonSignals {
    private weak var runner: LessonRunner?

    init(runner: LessonRunner) {
        self.runner = runner
    }

    func handle(_ event: AgentsPracticeEvent) {
        switch event {
        case .allowed: runner?.receive(.agentAllowed)
        case .opened: runner?.receive(.agentOpened)
        case .cleared: runner?.receive(.agentsCleared)
        case .denied, .replied: break
        }
    }

    func handle(_ event: UsagePracticeEvent) {
        switch event {
        case .openedAccounts: runner?.receive(.usageAccountsOpened)
        case .choseAccount: runner?.receive(.usageAccountChosen)
        case .choseRange: runner?.receive(.usageRangeChosen)
        }
    }
}

/// Turns what happens on the practice Shelf into lesson signals. A class the Shelf's callback holds,
/// so the callback doesn't keep the page (and through it the practice Shelf) alive.
@MainActor
private final class ShelfSignals {
    private weak var runner: LessonRunner?
    /// The item count at the last change, to tell an addition from other saves.
    private var itemCount = 0

    init(runner: LessonRunner) {
        self.runner = runner
    }

    func handle(_ event: ShelfEvent) {
        guard let runner else { return }
        switch event {
        case .itemsChanged(let count):
            if count > itemCount { runner.receive(.shelfItemAdded) }
            itemCount = count
        case .detailOpened: runner.receive(.shelfItemOpened)
        case .detailClosed: runner.receive(.shelfItemClosed)
        case .menuOpened: runner.receive(.shelfMenuOpened)
        case .dragOutEnded(let accepted): if accepted { runner.receive(.shelfDraggedOut) }
        case .selectionChanged(let count): if count >= 2 { runner.receive(.shelfSeveralSelected) }
        case .cleared: runner.receive(.shelfCleared)
        case .clipboardOpened: runner.receive(.shelfClipboardOpened)
        case .menuClosed, .airDropped: break
        }
    }
}

/// One step in the list: done ✓, skipped, the current one (highlighted, with how to do it) or still to come.
private struct StepRow<Extra: View>: View {
    let step: LessonStep
    let number: Int
    let status: StepStatus
    /// Ticks the step without doing it, for VoiceOver users (drags are hard without a pointer).
    let markDone: (() -> Void)?
    @ViewBuilder var extra: Extra
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            badge
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: step.symbol)
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.secondaryText)
                        .accessibilityHidden(true)
                    Text(step.title)
                        .font(.app(size: 13.5, weight: status == .current ? .bold : .medium))
                        .foregroundStyle(status == .upcoming ? AppPalette.secondaryText : AppPalette.primaryText)
                        .strikethrough(status == .skipped, color: AppPalette.tertiaryText)
                }
                if status == .current {
                    Text(step.detail)
                        .font(.app(size: 12.5))
                        .foregroundStyle(AppPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    extra
                }
            }
            // The first line sits level with the middle of the 26 pt badge.
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, status == .current ? 12 : 7)
        .background {
            if status == .current {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AppPalette.selection)
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(AppPalette.hairline)
                    }
            }
        }
        // A row with its own control (the shortcut recorder) keeps it reachable for VoiceOver.
        .accessibilityElement(children: markDone == nil && status == .current ? .contain : .combine)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityActions {
            if status == .current, let markDone {
                Button(String(localized: "Mark as Done"), action: markDone)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: status)
    }

    @ViewBuilder
    private var badge: some View {
        switch status {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.app(size: 19))
                .foregroundStyle(.white)
        case .skipped:
            Image(systemName: "arrow.uturn.forward.circle")
                .font(.app(size: 19))
                .foregroundStyle(AppPalette.tertiaryText)
        case .current, .upcoming:
            Text(number.formatted())
                .font(.app(size: 12, weight: .bold))
                .foregroundStyle(status == .current ? Color.black : AppPalette.secondaryText)
                .frame(width: 22, height: 22)
                .background(Circle().fill(status == .current ? Color.white : Color.clear))
                .overlay { if status == .upcoming { Circle().strokeBorder(AppPalette.hairlineStrong) } }
        }
    }

    private var accessibilityLabel: String {
        switch status {
        case .done: String(localized: "Step \(number), \(step.title): done")
        case .skipped: String(localized: "Step \(number), \(step.title): skipped")
        case .current: String(localized: "Step \(number), now: \(step.title). \(step.detail)")
        case .upcoming: String(localized: "Step \(number), \(step.title): still to do")
        }
    }
}

/// Practice files to drag onto the notch, and a box to drag Shelf items out to.
private struct PracticeTray: View {
    let files: [URL]
    @State private var isTargeted = false
    @State private var received = 0

    var body: some View {
        // One slim row, so the steps below stay close to the notch.
        HStack(spacing: 14) {
            SectionLabel(title: String(localized: "Practice files"))
                .fixedSize()
            HStack(spacing: 6) {
                ForEach(files, id: \.self) { url in
                    PracticeFileChip(url: url)
                }
            }
            Spacer(minLength: 12)
            dropBox
        }
        .padding(.horizontal, AppMetrics.cardInset)
        .padding(.vertical, 10)
    }

    /// Takes whatever is dragged out of the practice Shelf and keeps none of it.
    private var dropBox: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: received > 0 ? "checkmark" : "tray.and.arrow.up")
                .font(.app(size: 14, weight: .semibold))
                .motionContentTransition(.symbolEffect(.replace))
            Text(received > 0 ? String(localized: "Got it") : String(localized: "Drag items out to here"))
                .font(.app(size: 11.5, weight: .medium))
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(isTargeted ? AppPalette.primaryText : AppPalette.secondaryText)
        // Gives way a little in a narrow window, so the strip never overflows.
        .padding(.horizontal, 10)
        .frame(minWidth: 130, maxWidth: 170, minHeight: 52)
        .background(isTargeted ? AppPalette.selection : .clear, in: shape)
        .overlay {
            shape.strokeBorder(isTargeted ? Color.white.opacity(0.6) : AppPalette.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .image], isTargeted: $isTargeted) { _ in
            received += 1
            return true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(received > 0
            ? String(localized: "Box for items dragged out of the practice Shelf. Got it.")
            : String(localized: "Box to drag items out of the practice Shelf to")))
    }
}

/// A practice file you can pick up and drop on the practice notch.
private struct PracticeFileChip: View {
    let url: URL
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 30, height: 30)
            Text(url.lastPathComponent)
                .font(.app(size: 10.5, weight: .medium))
                .foregroundStyle(AppPalette.secondaryText)
                .lineLimit(1)
        }
        .frame(width: 70, height: 52)
        .background(isHovered ? AppPalette.hover : .clear, in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(.rect(cornerRadius: 10))
        .onHover { isHovered = $0 }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help(Text("Drag onto the notch"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Practice file \(url.lastPathComponent)"))
        .accessibilityHint(Text("Drag it onto the notch above."))
    }
}
