import AgentsCore
import Foundation

/// The words Agents shows, kept apart from the views so they can be tested.
enum AgentsText {
    /// How long, in one or two units: "40s", "4m", "2h 5m", "3d". Whole units, rounded down.
    static func span(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let (value, units): (Int, Set<Duration.UnitsFormatStyle.Unit>) = switch total {
        case ..<60: (total, [.seconds])
        case ..<3_600: (total / 60 * 60, [.minutes])
        case ..<86_400: (total / 60 * 60, [.hours, .minutes])
        default: (total / 86_400 * 86_400, [.days])
        }
        return Duration.seconds(value).formatted(.units(allowed: units, width: .narrow))
    }

    /// "Working · 4m", "Needs you · 40s", "Done · 2m ago".
    static func statusLine(_ status: AgentStatus, since: Date, now: Date) -> String {
        let time = span(now.timeIntervalSince(since))
        return status.isFinished
            ? String(localized: "\(status.label) · \(time) ago", comment: "Agent row: status and how long ago, e.g. Done · 2m ago")
            : String(localized: "\(status.label) · \(time)", comment: "Agent row: status and how long, e.g. Working · 4m")
    }

    /// Under the title: "project · step" while working, "project · request" while it needs you, else "project".
    /// "project" is the folder, or what Settings put in its place (`AgentThread.byline`).
    static func subtitle(_ thread: AgentThread) -> String {
        let detail: String? = switch thread.status {
        case .working: thread.step
        case .needsYou: thread.approval.map { asks($0.review) } ?? thread.request
        // A finished cloud agent's pull request shows where its CI checks stand; a local one, what it changed.
        case .done, .stopped, .failed: thread.checks?.label ?? thread.doneSummary.map(doneLine)
        }
        return [thread.byline ?? thread.project, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What a finished agent changed, on one line: "readme-refresh · 3 files · +48 −12".
    static func doneLine(_ summary: DoneSummary) -> String {
        [summary.branch, changes(summary)].compactMap { $0 }.joined(separator: " · ")
    }

    /// "3 files · +48 −12", "No changes".
    static func changes(_ summary: DoneSummary) -> String {
        guard summary.hasChanges else { return String(localized: "No changes", comment: "Finished agent: it changed no files") }
        let files = summary.filesChanged == 1 ? String(localized: "1 file", comment: "Finished agent: files it changed")
            : String(localized: "\(summary.filesChanged) files", comment: "Finished agent: files it changed")
        return "\(files) · +\(summary.insertions) −\(summary.deletions)"
    }

    /// "On readme-refresh, 3 files changed, 48 lines added, 12 lines removed."
    static func spoken(_ summary: DoneSummary) -> String {
        guard summary.hasChanges else { return changes(summary) }
        let counts = String(localized: "\(summary.filesChanged) files changed, \(summary.insertions) lines added, \(summary.deletions) lines removed",
                            comment: "VoiceOver: what a finished agent changed")
        guard let branch = summary.branch else { return counts }
        return String(localized: "On \(branch), \(counts)", comment: "VoiceOver: the branch a finished agent worked on, then what it changed")
    }

    /// "Last commit: Rewrite the install steps".
    static func lastCommit(_ subject: String) -> String {
        String(localized: "Last commit: \(subject)", comment: "Finished agent: the subject of the last commit it made")
    }

    /// What Copy summary puts on the clipboard: "Update the README (docs) · readme-refresh · 3 files · +48 −12
    /// · Last commit: Rewrite the install steps".
    static func copyText(_ thread: AgentThread, _ summary: DoneSummary) -> String {
        let name = thread.project.isEmpty ? thread.title : "\(thread.title) (\(thread.project))"
        return [name, doneLine(summary), summary.lastCommit.map(lastCommit)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The row's preview: the tool and the app it runs in, "Claude Code in T3 Code". Just the tool when
    /// the app isn't known or is the tool's own ("Codex", "Cursor").
    static func harness(_ thread: AgentThread) -> String {
        let tool = thread.tool.name
        guard let host = thread.hostName?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty,
              host.caseInsensitiveCompare(tool) != .orderedSame else { return tool }
        return String(localized: "\(tool) in \(host)", comment: "Agent row preview: the AI tool and the app it runs in, e.g. Claude Code in Terminal")
    }

    /// What a request the notch can answer asks for, ahead of the command or change itself: "Wants to
    /// run:", "Wants to change Button.tsx".
    static func asks(_ review: AgentReview) -> String {
        switch review.content {
        case .command: return String(localized: "Wants to run:", comment: "Agent permission request, the whole command follows")
        case .read: return String(localized: "Wants to read:", comment: "Agent permission request, the file follows")
        case .edit(let change):
            let name = String(change.path.joined().split(separator: "/").last ?? "")
            return switch change.action {
            case .change: String(localized: "Wants to change \(name)", comment: "Agent permission request: a file's name")
            case .create: String(localized: "Wants to create \(name)", comment: "Agent permission request: a file's name")
            case .replace: String(localized: "Wants to replace \(name)", comment: "Agent permission request: a file's name")
            case .delete: String(localized: "Wants to delete \(name)", comment: "Agent permission request: a file's name")
            }
        }
    }

    /// The lines a command or a file to read shows in its row; none for a change (it has a review screen).
    static func rowLines(_ review: AgentReview?) -> [String] {
        switch review?.content {
        case .command(let lines), .read(let lines): lines
        case .edit, nil: []
        }
    }

    /// Above a change on the review screen: "Wants to change", "Wants to create a file"…
    static func action(_ change: AgentReview.FileChange) -> String {
        switch change.action {
        case .change: String(localized: "Wants to change", comment: "Agent review screen, above the file's location")
        case .create: String(localized: "Wants to create", comment: "Agent review screen, above the file's location")
        case .replace: String(localized: "Wants to replace the whole file", comment: "Agent review screen, above the file's location")
        case .delete: String(localized: "Wants to delete", comment: "Agent review screen, above the file's location")
        }
    }

    static func warning(_ warning: AgentReview.FileChange.Warning) -> String {
        switch warning {
        case .outsideProject: String(localized: "This file is outside the project.", comment: "Agent review screen warning")
        case .runsCode: String(localized: "Changes here can run code or change how your tools behave.", comment: "Agent review screen warning")
        }
    }

    /// "Removed: …", "Added: …" for VoiceOver, one per line of the change.
    static func spoken(_ line: AgentReview.FileChange.Line) -> String {
        switch line.kind {
        case .removed: String(localized: "Removed: \(line.text)", comment: "VoiceOver: a removed line of a change")
        case .added: String(localized: "Added: \(line.text)", comment: "VoiceOver: an added line of a change")
        case .context: String(localized: "Unchanged: \(line.text)", comment: "VoiceOver: an unchanged line around a change")
        case .gap: String(localized: "Elsewhere in the file:", comment: "VoiceOver: a break between parts of a change")
        }
    }

    /// "2 working · 1 needs you", with "1 done" for finished threads when asked. `nil` when there's nothing.
    static func summary(_ threads: [AgentThread], includesFinished: Bool) -> String? {
        let working = threads.count { $0.status == .working }
        let needing = threads.count { $0.status.needsYou }
        let finished = includesFinished ? threads.count { $0.status.isFinished } : 0
        var parts: [String] = []
        if working > 0 { parts.append(String(localized: "\(working) working", comment: "Agents summary")) }
        if needing == 1 { parts.append(String(localized: "1 needs you", comment: "Agents summary")) }
        if needing > 1 { parts.append(String(localized: "\(needing) need you", comment: "Agents summary")) }
        if finished > 0 { parts.append(String(localized: "\(finished) done", comment: "Agents summary: finished threads")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// One short part for a Small Home widget: who needs you first, else how many are working.
    static func shortSummary(_ threads: [AgentThread]) -> String? {
        let needing = threads.count { $0.status.needsYou }
        if needing == 1 { return String(localized: "1 needs you", comment: "Agents summary") }
        if needing > 1 { return String(localized: "\(needing) need you", comment: "Agents summary") }
        let working = threads.count { $0.status == .working }
        return working > 0 ? String(localized: "\(working) working", comment: "Agents summary") : nil
    }

    /// The strip under the notch: who it is and what happened ("Claude · web-app", "needs you").
    static func peek(_ alert: AgentAlert) -> (subject: String, verb: String) {
        let thread = alert.thread
        let subject = "\(thread.tool.shortName) · \(thread.project.isEmpty ? thread.title : thread.project)"
        let verb: String = switch alert.kind {
        case .needsYou: String(localized: "needs you", comment: "Agent peek, after the project's name")
        case .finished: String(localized: "finished", comment: "Agent peek, after the project's name")
        case .failed: String(localized: "stopped with an error", comment: "Agent peek, after the project's name")
        }
        return (subject, verb)
    }

    /// After "finished" on the peek: what it changed, "3 files · +48 −12".
    static func peekDetail(_ alert: AgentAlert) -> String? {
        guard alert.kind == .finished, let summary = alert.thread.doneSummary else { return nil }
        return changes(summary)
    }

    /// "1 subagent", "2 subagents".
    static func subagents(_ count: Int) -> String {
        count == 1 ? String(localized: "1 subagent", comment: "Agent row: helpers the thread started")
            : String(localized: "\(count) subagents", comment: "Agent row: helpers the thread started")
    }

    /// For VoiceOver, one row: "Fix the login redirect, Claude Code in T3 Code, web-app · Running tests, Working · 4m,
    /// 2 subagents".
    static func spoken(_ thread: AgentThread, now: Date) -> String {
        [thread.title, harness(thread), thread.status.isFinished ? thread.byline ?? thread.project : subtitle(thread),
         thread.status.isFinished ? thread.doneSummary.map(spoken) ?? "" : "",
         thread.status.isFinished ? thread.doneSummary?.lastCommit.map(lastCommit) ?? "" : "",
         thread.approval?.review.text ?? "",
         statusLine(thread.status, since: thread.statusSince, now: now),
         thread.quickReplyNotice ?? "",
         thread.subagents.isEmpty ? "" : subagents(thread.subagents.count)]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "Subagent, Check the session cookie, Working · 3m".
    static func spoken(_ subagent: AgentSubagent, now: Date) -> String {
        [String(localized: "Subagent", comment: "VoiceOver: a helper under an agent thread"), subagent.title,
         statusLine(subagent.status, since: subagent.statusSince, now: now)].joined(separator: ", ")
    }

    /// Read while the notch is compact: "2 agents need you".
    static func spoken(_ attention: AgentsAttention) -> String {
        switch attention {
        case .needsYou(let count):
            count == 1 ? String(localized: "An agent needs you", comment: "VoiceOver, compact notch")
                : String(localized: "\(count) agents need you", comment: "VoiceOver, compact notch")
        case .failed(let count):
            count == 1 ? String(localized: "An agent stopped with an error", comment: "VoiceOver, compact notch")
                : String(localized: "\(count) agents stopped with an error", comment: "VoiceOver, compact notch")
        case .finished(let count):
            count == 1 ? String(localized: "An agent finished", comment: "VoiceOver, compact notch")
                : String(localized: "\(count) agents finished", comment: "VoiceOver, compact notch")
        case .working(let count):
            count == 1 ? String(localized: "An agent is working", comment: "VoiceOver, compact notch")
                : String(localized: "\(count) agents are working", comment: "VoiceOver, compact notch")
        }
    }
}

extension AgentsAttention {
    var count: Int {
        switch self {
        case .needsYou(let count), .failed(let count), .finished(let count), .working(let count): count
        }
    }

    /// The mark that stands for it in the ear.
    var status: AgentStatus {
        switch self {
        case .needsYou: .needsYou(.permission)
        case .failed: .failed
        case .finished: .done
        case .working: .working
        }
    }
}
