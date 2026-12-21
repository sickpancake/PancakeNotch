import Foundation

/// The hands-on lessons on the app window's Learn page.
public enum LessonID: String, CaseIterable, Identifiable, Sendable {
    case basics, home, nowPlaying, shelf, agents, aiUsage, timer, keepAwake, notes, calendar, github

    public var id: Self { self }
}

/// Something the lesson noticed the user do. The app maps notch states / Shelf events to these.
public enum LessonSignal: Hashable, Sendable {
    case notchOpened, notchShrunk, notchClosed, shortcutSet,
         shelfItemAdded, shelfItemOpened, shelfItemClosed, shelfMenuOpened,
         shelfDraggedOut, shelfSeveralSelected, shelfCleared, shelfClipboardOpened,
         musicPaused, musicPlayed, musicSkipped, musicSeeked, musicModeChanged, musicArtworkClicked,
         moduleSwitched, homeOpened, homeWidgetOpened, libraryModuleOpened,
         agentAllowed, agentOpened, agentsCleared,
         usageAccountsOpened, usageAccountChosen, usageRangeChosen,
         timerStarted, timerPausedAndResumed, timerStopped, timerCustomStarted, stopwatchLapped,
         keepAwakeTurnedOn, keepAwakeExtended, keepAwakeTurnedOff,
         noteWritten, notePinned, noteFound, noteDropped, noteDeleted,
         calendarJoined, githubPageSwitched, githubOpened
}

/// One thing to try in a lesson. It ticks when its `signal` arrives.
public struct LessonStep: Identifiable, Sendable {
    public let id: String
    /// Short and imperative ("Hover to open").
    public let title: String
    /// One or two sentences on how to do it.
    public let detail: String
    /// SF Symbol name.
    public let symbol: String
    public let signal: LessonSignal
    /// Skipping it still lets the lesson count as done (e.g. picking a shortcut is up to you).
    public let isOptional: Bool

    public init(id: String, title: String, detail: String, symbol: String, signal: LessonSignal, isOptional: Bool = false) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.signal = signal
        self.isOptional = isOptional
    }
}

/// A short, hands-on walk through one part of the app.
public struct Lesson: Identifiable, Sendable {
    public let id: LessonID
    public let title: String
    public let summary: String
    /// SF Symbol name.
    public let symbol: String
    public let steps: [LessonStep]

    public init(id: LessonID, title: String, summary: String, symbol: String, steps: [LessonStep]) {
        self.id = id
        self.title = title
        self.summary = summary
        self.symbol = symbol
        self.steps = steps
    }

    /// Every lesson, in the order the Learn page shows them.
    public static var all: [Lesson] { [basics, home, nowPlaying, shelf, agents, aiUsage, timer, keepAwake, notes, calendar, github] }

    public static func lesson(_ id: LessonID) -> Lesson {
        switch id {
        case .basics: basics
        case .home: home
        case .nowPlaying: nowPlaying
        case .shelf: shelf
        case .agents: agents
        case .aiUsage: aiUsage
        case .timer: timer
        case .keepAwake: keepAwake
        case .notes: notes
        case .calendar: calendar
        case .github: github
        }
    }

    /// Opening, shrinking and closing the notch, plus the keyboard shortcut.
    public static let basics = Lesson(
        id: .basics,
        title: String(localized: "Notch basics", comment: "Lesson title"),
        summary: String(localized: "Open the notch, keep it small, close it.", comment: "Lesson summary"),
        symbol: "rectangle.topthird.inset.filled",
        steps: [
            LessonStep(
                id: "basics.open",
                title: String(localized: "Open the notch", comment: "Lesson step title"),
                detail: String(localized: "Hover over the notch to open it, or click it if Open on click only is on.", comment: "Lesson step detail"),
                symbol: "cursorarrow.rays",
                signal: .notchOpened
            ),
            LessonStep(
                id: "basics.shrink",
                title: String(localized: "Click to keep it small", comment: "Lesson step title"),
                detail: String(localized: "Click an empty spot in the open notch and it shrinks to a small strip that stays put.", comment: "Lesson step detail"),
                symbol: "hand.tap",
                signal: .notchShrunk
            ),
            LessonStep(
                id: "basics.close",
                title: String(localized: "Click again to close", comment: "Lesson step title"),
                detail: String(localized: "Hover or click to open it again, then click an empty spot once more and it closes all the way.", comment: "Lesson step detail"),
                symbol: "xmark.circle",
                signal: .notchClosed
            ),
            LessonStep(
                id: "basics.shortcut",
                title: String(localized: "Pick a shortcut", comment: "Lesson step title"),
                detail: String(localized: "A key combination opens and closes the notch from any app. Set one below, or skip this step.", comment: "Lesson step detail"),
                symbol: "command",
                signal: .shortcutSet,
                isOptional: true
            ),
        ]
    )

    /// Home's widgets: bringing Home up, using a widget's own button, opening a module from its widget, and
    /// finding one in the Library beside it.
    public static let home = Lesson(
        id: .home,
        title: String(localized: "Home", comment: "Lesson title"),
        summary: String(localized: "Your widgets: use them, and open a module from one.", comment: "Lesson summary"),
        symbol: "house",
        steps: [
            LessonStep(
                id: "home.open",
                title: String(localized: "Open Home", comment: "Lesson step title"),
                detail: String(localized: "Open the notch, then click the house at its top left. Home shows a widget for each module.", comment: "Lesson step detail"),
                symbol: "house",
                signal: .homeOpened
            ),
            LessonStep(
                id: "home.button",
                title: String(localized: "Start a timer from Home", comment: "Lesson step title"),
                detail: String(localized: "Widgets have buttons of their own: click 5 min on the Timer widget.", comment: "Lesson step detail"),
                symbol: "timer",
                signal: .timerStarted
            ),
            LessonStep(
                id: "home.widget",
                title: String(localized: "Open a module from its widget", comment: "Lesson step title"),
                detail: String(localized: "Go back to Home and click a widget away from its buttons: the notch shows that module. To move, add or resize widgets, pick Home in the sidebar.", comment: "Lesson step detail"),
                symbol: "hand.tap",
                signal: .homeWidgetOpened
            ),
            LessonStep(
                id: "home.library",
                title: String(localized: "Find a module in the Library", comment: "Lesson step title"),
                detail: String(localized: "Click the grid beside the house (or swipe sideways on Home), type a module's name and press Return. Every module is there, even ones without a tab.", comment: "Lesson step detail"),
                symbol: "square.grid.2x2",
                signal: .libraryModuleOpened
            ),
        ]
    )

    /// Pausing, skipping and jumping around in a pretend song, then moving to another module.
    public static let nowPlaying = Lesson(
        id: .nowPlaying,
        title: String(localized: "Now Playing", comment: "Lesson title"),
        summary: String(localized: "Control your music from the notch.", comment: "Lesson summary"),
        symbol: "music.note",
        steps: [
            LessonStep(
                id: "nowPlaying.open",
                title: String(localized: "Open the player", comment: "Lesson step title"),
                detail: String(localized: "A pretend song is playing: see its album art and sound bars beside the notch? Hover or click the notch to open it.", comment: "Lesson step detail"),
                symbol: "cursorarrow.rays",
                signal: .notchOpened
            ),
            LessonStep(
                id: "nowPlaying.pause",
                title: String(localized: "Pause the song", comment: "Lesson step title"),
                detail: String(localized: "Click the pause button in the middle.", comment: "Lesson step detail"),
                symbol: "pause.fill",
                signal: .musicPaused
            ),
            LessonStep(
                id: "nowPlaying.play",
                title: String(localized: "Play it again", comment: "Lesson step title"),
                detail: String(localized: "The same button carries on where you left off.", comment: "Lesson step detail"),
                symbol: "play.fill",
                signal: .musicPlayed
            ),
            LessonStep(
                id: "nowPlaying.skip",
                title: String(localized: "Skip to the next song", comment: "Lesson step title"),
                detail: String(localized: "Click the forward button. The back button goes to the start of the song, then the one before.", comment: "Lesson step detail"),
                symbol: "forward.fill",
                signal: .musicSkipped
            ),
            LessonStep(
                id: "nowPlaying.seek",
                title: String(localized: "Jump to another part", comment: "Lesson step title"),
                detail: String(localized: "Drag along the progress bar, or click anywhere on it.", comment: "Lesson step detail"),
                symbol: "timeline.selection",
                signal: .musicSeeked
            ),
            LessonStep(
                id: "nowPlaying.modes",
                title: String(localized: "Turn on shuffle or repeat", comment: "Lesson step title"),
                detail: String(localized: "The small buttons at either end. They light up while they're on.", comment: "Lesson step detail"),
                symbol: "shuffle",
                signal: .musicModeChanged
            ),
            LessonStep(
                id: "nowPlaying.artwork",
                title: String(localized: "Click the album art", comment: "Lesson step title"),
                detail: String(localized: "In your real notch, this brings the app that's playing to the front.", comment: "Lesson step detail"),
                symbol: "arrow.up.forward.app",
                signal: .musicArtworkClicked
            ),
            LessonStep(
                id: "nowPlaying.switch",
                title: String(localized: "Switch to the Shelf", comment: "Lesson step title"),
                detail: String(localized: "Pick it at the top left of the open notch, or swipe sideways there with two fingers.", comment: "Lesson step detail"),
                symbol: "rectangle.2.swap",
                signal: .moduleSwitched
            ),
        ]
    )

    /// Adding, opening, sharing and clearing items on the Shelf.
    public static let shelf = Lesson(
        id: .shelf,
        title: String(localized: "Shelf", comment: "Lesson title"),
        summary: String(localized: "Keep files, text and links in the notch.", comment: "Lesson summary"),
        symbol: "tray",
        steps: [
            LessonStep(
                id: "shelf.add",
                title: String(localized: "Drop a file on the notch", comment: "Lesson step title"),
                detail: String(localized: "Drag one of the practice files onto the notch.", comment: "Lesson step detail"),
                symbol: "tray.and.arrow.down",
                signal: .shelfItemAdded
            ),
            LessonStep(
                id: "shelf.open",
                title: String(localized: "Click it", comment: "Lesson step title"),
                detail: String(localized: "Click the item for a big preview.", comment: "Lesson step detail"),
                symbol: "hand.point.up.left",
                signal: .shelfItemOpened
            ),
            LessonStep(
                id: "shelf.back",
                title: String(localized: "Go back", comment: "Lesson step title"),
                detail: String(localized: "The arrow at the top left, or the Esc key, takes you back to your items.", comment: "Lesson step detail"),
                symbol: "chevron.left",
                signal: .shelfItemClosed
            ),
            LessonStep(
                id: "shelf.menu",
                title: String(localized: "Right-click an item", comment: "Lesson step title"),
                detail: String(localized: "Copy, AirDrop, Share and Remove live here.", comment: "Lesson step detail"),
                symbol: "contextualmenu.and.cursorarrow",
                signal: .shelfMenuOpened
            ),
            LessonStep(
                id: "shelf.dragOut",
                title: String(localized: "Drag an item out", comment: "Lesson step title"),
                detail: String(localized: "Drag it out of the notch into the dashed box, or anywhere you want a copy.", comment: "Lesson step detail"),
                symbol: "tray.and.arrow.up",
                signal: .shelfDraggedOut
            ),
            LessonStep(
                id: "shelf.select",
                title: String(localized: "Pick several", comment: "Lesson step title"),
                detail: String(localized: "Hold ⌘ and click two items.", comment: "Lesson step detail"),
                symbol: "command",
                signal: .shelfSeveralSelected
            ),
            LessonStep(
                id: "shelf.clear",
                title: String(localized: "Clear the Shelf", comment: "Lesson step title"),
                detail: String(localized: "Click Clear all, then click it again to confirm.", comment: "Lesson step detail"),
                symbol: "trash",
                signal: .shelfCleared
            ),
            LessonStep(
                id: "shelf.clipboard",
                title: String(localized: "Find something you copied", comment: "Lesson step title"),
                detail: String(localized: "Click Clipboard, or press Tab, to see your recent copies. Click one to copy it again.", comment: "Lesson step detail"),
                symbol: "doc.on.clipboard",
                signal: .shelfClipboardOpened
            ),
        ]
    )

    /// Answering a request, opening a thread and clearing the finished ones, on pretend agents.
    public static let agents = Lesson(
        id: .agents,
        title: String(localized: "Agents", comment: "Lesson title"),
        summary: String(localized: "See your AI agents and answer them.", comment: "Lesson summary"),
        symbol: "sparkles",
        steps: [
            LessonStep(
                id: "agents.allow",
                title: String(localized: "Allow a request", comment: "Lesson step title"),
                detail: String(localized: "A pretend agent wants to run a command. Open the notch and click Allow once. Deny says no.", comment: "Lesson step detail"),
                symbol: "checkmark.circle",
                signal: .agentAllowed
            ),
            LessonStep(
                id: "agents.open",
                title: String(localized: "Open a thread", comment: "Lesson step title"),
                detail: String(localized: "Click a thread to go to its app. In your real notch, that brings the app to the front.", comment: "Lesson step detail"),
                symbol: "arrow.up.forward.app",
                signal: .agentOpened
            ),
            LessonStep(
                id: "agents.clear",
                title: String(localized: "Clear finished", comment: "Lesson step title"),
                detail: String(localized: "Click Clear finished, beside the notch, to remove the threads that are done.", comment: "Lesson step detail"),
                symbol: "trash",
                signal: .agentsCleared
            ),
        ]
    )

    /// Choosing an account and a range on pretend accounts.
    public static let aiUsage = Lesson(
        id: .aiUsage,
        title: String(localized: "AI Usage", comment: "Lesson title"),
        summary: String(localized: "Check your plan limits and token use.", comment: "Lesson summary"),
        symbol: "gauge.with.dots.needle.50percent",
        steps: [
            LessonStep(
                id: "aiUsage.accounts",
                title: String(localized: "Open the account menu", comment: "Lesson step title"),
                detail: String(localized: "These are pretend accounts. Open the notch, then click the account at the top to see the list.", comment: "Lesson step detail"),
                symbol: "person.crop.circle",
                signal: .usageAccountsOpened
            ),
            LessonStep(
                id: "aiUsage.account",
                title: String(localized: "Pick an account", comment: "Lesson step title"),
                detail: String(localized: "Choose one to see its limits. All accounts adds token use and API value together; limits stay separate. By default, a short pop-up tells you when a limit you used resets. Try Show example in the AI Usage module settings.", comment: "Lesson step detail"),
                symbol: "person.2",
                signal: .usageAccountChosen
            ),
            LessonStep(
                id: "aiUsage.range",
                title: String(localized: "Change the range", comment: "Lesson step title"),
                detail: String(localized: "Switch between Today, 7 days and 30 days to see more or less history.", comment: "Lesson step detail"),
                symbol: "calendar",
                signal: .usageRangeChosen
            ),
        ]
    )

    /// A quick timer to Done, pausing on the way, your own time on the wheels, and a stopwatch lap.
    public static let timer = Lesson(
        id: .timer,
        title: String(localized: "Timer", comment: "Lesson title"),
        summary: String(localized: "Time things from the notch: a timer and a stopwatch.", comment: "Lesson summary"),
        symbol: "timer",
        steps: [
            LessonStep(
                id: "timer.start",
                title: String(localized: "Start a quick timer", comment: "Lesson step title"),
                detail: String(localized: "Hover the notch to open it, then click the 10-second button at the top left.", comment: "Lesson step detail"),
                symbol: "play.fill",
                signal: .timerStarted
            ),
            LessonStep(
                id: "timer.pause",
                title: String(localized: "Pause it and carry on", comment: "Lesson step title"),
                detail: String(localized: "Click the pause button, then the play button. The time beside the notch stops while it's paused.", comment: "Lesson step detail"),
                symbol: "pause.fill",
                signal: .timerPausedAndResumed
            ),
            LessonStep(
                id: "timer.done",
                title: String(localized: "Stop it when it's done", comment: "Lesson step title"),
                detail: String(localized: "When the time is up you hear a sound and the notch opens on Done. Click Stop. Beside the notch it says Done until you do.", comment: "Lesson step detail"),
                symbol: "bell.fill",
                signal: .timerStopped
            ),
            LessonStep(
                id: "timer.custom",
                title: String(localized: "Set your own time", comment: "Lesson step title"),
                detail: String(localized: "Scroll or drag a wheel, or click it and type, then click Start.", comment: "Lesson step detail"),
                symbol: "dial.medium",
                signal: .timerCustomStarted
            ),
            LessonStep(
                id: "timer.lap",
                title: String(localized: "Time a lap", comment: "Lesson step title"),
                detail: String(localized: "Click Stopwatch at the top right, start it, then click the flag to mark a lap.", comment: "Lesson step detail"),
                symbol: "flag.fill",
                signal: .stopwatchLapped
            ),
        ]
    )

    /// Keep the Mac awake for a while, add half an hour, then turn it off.
    public static let keepAwake = Lesson(
        id: .keepAwake,
        title: String(localized: "Keep Awake", comment: "Lesson title"),
        summary: String(localized: "Stop your Mac falling asleep while something runs.", comment: "Lesson summary"),
        symbol: "cup.and.heat.waves",
        steps: [
            LessonStep(
                id: "keepAwake.on",
                title: String(localized: "Keep your Mac awake for 30 minutes", comment: "Lesson step title"),
                detail: String(localized: "Hover the notch to open it, then click 30 min under Keep awake for. It turns off when the time runs out, even if an agent is still working. A coffee cup shows beside the notch while it's on.", comment: "Lesson step detail"),
                symbol: "cup.and.heat.waves.fill",
                signal: .keepAwakeTurnedOn
            ),
            LessonStep(
                id: "keepAwake.more",
                title: String(localized: "Add half an hour", comment: "Lesson step title"),
                detail: String(localized: "Click +30 min. The page says until when, and how long is left.", comment: "Lesson step detail"),
                symbol: "plus",
                signal: .keepAwakeExtended
            ),
            LessonStep(
                id: "keepAwake.off",
                title: String(localized: "Turn it off", comment: "Lesson step title"),
                detail: String(localized: "Click Turn Off: your Mac sleeps as usual again. It also turns on by itself while an AI agent works or a file converts, if you leave that on in its settings.", comment: "Lesson step detail"),
                symbol: "power",
                signal: .keepAwakeTurnedOff
            ),
        ]
    )

    /// Write a note, pin it, find one, make one from dropped text, then delete one.
    public static let notes = Lesson(
        id: .notes,
        title: String(localized: "Notes", comment: "Lesson title"),
        summary: String(localized: "Jot things down for later, right in the notch.", comment: "Lesson summary"),
        symbol: "note.text",
        steps: [
            LessonStep(
                id: "notes.write",
                title: String(localized: "Write a note", comment: "Lesson step title"),
                detail: String(localized: "Open the notch, go to Notes and click New Note (or press ⌘N). Type anything: the first line is its title, and it saves as you type.", comment: "Lesson step detail"),
                symbol: "square.and.pencil",
                signal: .noteWritten
            ),
            LessonStep(
                id: "notes.pin",
                title: String(localized: "Pin it to the top", comment: "Lesson step title"),
                detail: String(localized: "Click the pin above the note. Pinned notes stay at the top of the list and on the Notes widget.", comment: "Lesson step detail"),
                symbol: "pin",
                signal: .notePinned
            ),
            LessonStep(
                id: "notes.find",
                title: String(localized: "Find a note", comment: "Lesson step title"),
                detail: String(localized: "Press ⌘F and type “pancake”. Only the notes with that word stay in the list, with it highlighted. The arrows move through them and Return opens one; Esc clears the search.", comment: "Lesson step detail"),
                symbol: "magnifyingglass",
                signal: .noteFound
            ),
            LessonStep(
                id: "notes.drop",
                title: String(localized: "Drop text to make a note", comment: "Lesson step title"),
                detail: String(localized: "Drag some selected text or a .txt file onto the notch's Notes page. Text files dropped on the Shelf become notes too, unless you turn that off in Notes' settings.", comment: "Lesson step detail"),
                symbol: "note.text.badge.plus",
                signal: .noteDropped
            ),
            LessonStep(
                id: "notes.delete",
                title: String(localized: "Delete a note", comment: "Lesson step title"),
                detail: String(localized: "Click the trash can, or press ⌘⌫. Changed your mind? Click Undo under the list before the notch closes.", comment: "Lesson step detail"),
                symbol: "trash",
                signal: .noteDeleted
            ),
        ]
    )

    /// See what's next beside the notch, then join the practice call.
    public static let calendar = Lesson(
        id: .calendar,
        title: String(localized: "Calendar", comment: "Lesson title"),
        summary: String(localized: "See a practice meeting count down, then try Join.", comment: "Lesson summary"),
        symbol: "calendar",
        steps: [
            LessonStep(
                id: "calendar.open",
                title: String(localized: "Open your day", comment: "Lesson step title"),
                detail: String(localized: "A ring beside the notch drains as your next meeting gets close: here, a practice one in two minutes. Hover the notch to see what's left today, side by side.", comment: "Lesson step detail"),
                symbol: "calendar",
                signal: .notchOpened
            ),
            LessonStep(
                id: "calendar.join",
                title: String(localized: "Join the meeting", comment: "Lesson step title"),
                detail: String(localized: "Click Join on a practice meeting, like Design sync. Nothing opens. If a meeting starts without you, it waits beside the notch until you join or click Not Now.", comment: "Lesson step detail"),
                symbol: "video.fill",
                signal: .calendarJoined
            ),
        ]
    )

    /// See a pull request waiting for review, switch to issues and open one in the practice list.
    public static let github = Lesson(
        id: .github,
        title: String(localized: "GitHub", comment: "Lesson title"),
        summary: String(localized: "Track reviews, checks and issues from the notch.", comment: "Lesson summary"),
        symbol: "arrow.triangle.pull",
        steps: [
            LessonStep(
                id: "github.open",
                title: String(localized: "Open your pull requests", comment: "Lesson step title"),
                detail: String(localized: "An orange ! beside the notch says a practice pull request needs your review. Hover the notch to see the list.", comment: "Lesson step detail"),
                symbol: "arrow.triangle.pull",
                signal: .notchOpened
            ),
            LessonStep(
                id: "github.issues",
                title: String(localized: "Switch to Issues", comment: "Lesson step title"),
                detail: String(localized: "Click Issues beside the notch. Assigned and mentioned issues show their labels as grey capsules.", comment: "Lesson step detail"),
                symbol: "number.circle",
                signal: .githubPageSwitched
            ),
            LessonStep(
                id: "github.openOne",
                title: String(localized: "Open one", comment: "Lesson step title"),
                detail: String(localized: "Click Review or Open on a row. In the real module it opens GitHub in your browser; here nothing opens.", comment: "Lesson step detail"),
                symbol: "arrow.up.forward.app",
                signal: .githubOpened
            ),
        ]
    )
}
