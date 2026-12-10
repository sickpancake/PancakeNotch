import Foundation
import SQLite3

/// Codex's plan limits as one rollout last reported them (`token_count` → `rate_limits`).
struct CodexRateLimits: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        let usedPercent: Double
        let windowMinutes: Double?
        let resetsAt: Date?
    }

    let primary: Window?
    let secondary: Window?
    let plan: String?
    let seenAt: Date

    init?(_ object: [String: Any], at date: Date) {
        func window(_ key: String) -> Window? {
            guard let value = object[key] as? [String: Any], let used = AccountIdentity.number(value["used_percent"]) else { return nil }
            return Window(usedPercent: used, windowMinutes: AccountIdentity.number(value["window_minutes"]),
                          resetsAt: AccountIdentity.number(value["resets_at"]).map { Date(timeIntervalSince1970: $0) })
        }
        primary = window("primary")
        secondary = window("secondary")
        guard primary != nil || secondary != nil else { return nil }
        plan = object["plan_type"] as? String
        seenAt = date
    }

    /// Session (the 5-hour window) and Weekly, whichever way round Codex reports them.
    var limits: [UsageLimit] {
        [primary, secondary].compactMap { $0 }.map { window in
            let minutes = window.windowMinutes ?? 0
            let kind: UsageLimit.Kind = minutes >= 24 * 60 ? .weekly : .session
            return UsageLimit(kind: kind, usedPercent: window.usedPercent, resetsAt: window.resetsAt,
                              window: minutes > 0 ? minutes * 60 : nil)
        }
        .sorted { $0.kind == .session && $1.kind != .session }
    }
}

/// What one Codex rollout (`sessions/YYYY/MM/DD/rollout-…jsonl`) says about its thread, kept up to date
/// as lines are added (ADR-0037). Only short lines and the first line are decoded; long tool output is
/// skipped by looking at each line's start.
struct CodexRollout: Sendable {
    var offset: UInt64 = 0
    var threadID: String?
    var cwd: String?
    var originator: String?
    /// A helper thread (a spawned subagent, an automatic review): not shown on its own.
    var isHelper = false
    /// A spawned subagent's thread: it shows under that one.
    var parentThreadID: String?
    /// A spawned subagent's name and task ("Copernicus · kimi qwen signals").
    var subagentTitle: String?
    var status: AgentStatus?
    var statusAt: Date?
    var step: String?
    /// The last message the user sent (one line).
    var lastMessage: String?

    /// Reads the lines from `offset` on. Returns whether anything about the thread changed.
    mutating func read(_ url: URL) -> Bool {
        var changed = false
        offset = JSONLines.read(url, from: offset) { line in
            if consume(line) { changed = true }
        }
        return changed
    }

    /// Catches up on a file seen for the first time from its head and its last 512 KB, without reading
    /// the whole thing.
    mutating func readTail(_ url: URL) {
        if let first = JSONLines.firstLine(of: url) { _ = consume(Data(first.utf8)) }
        for line in JSONLines.tail(of: url, bytes: 512 * 1024) ?? [] { _ = consume(Data(line.utf8)) }
        // A last line still being written is read whole next time.
        offset = JSONLines.endOfLastLine(of: url)
    }

    mutating func consume(_ line: Data) -> Bool {
        let head = String(decoding: line.prefix(200), as: UTF8.self)
        let kind: LineKind
        if head.contains("\"type\":\"session_meta\"") {
            kind = .meta
        } else if head.contains("\"type\":\"event_msg\"") {
            guard let event = ["task_started", "task_complete", "turn_aborted", "user_message", "\"error\""]
                .first(where: { head.contains($0) }) else { return false }
            kind = .event(event)
        } else if head.contains("\"type\":\"response_item\""), head.contains("\"role\":\"user\"") {
            kind = .userMessage
        } else if head.contains("\"type\":\"response_item\""),
                  head.contains("\"function_call\"") || head.contains("\"custom_tool_call\"") || head.contains("\"local_shell_call\"") {
            kind = .call
        } else {
            return false
        }
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = object["payload"] as? [String: Any] else { return false }
        let date = (object["timestamp"] as? String).flatMap(CodexRollout.date) ?? .now
        switch kind {
        case .meta:
            threadID = payload["id"] as? String ?? payload["session_id"] as? String
            cwd = payload["cwd"] as? String
            originator = payload["originator"] as? String
            let subagent = (payload["source"] as? [String: Any])?["subagent"]
            isHelper = subagent != nil
            let spawn = (subagent as? [String: Any])?["thread_spawn"] as? [String: Any]
            parentThreadID = spawn?["parent_thread_id"] as? String
            subagentTitle = spawn.flatMap(Self.subagentTitle)
            return true
        case .event:
            switch payload["type"] as? String {
            case "task_started": set(.working, at: date)
            // A turn that ended on an error (a usage limit, a lost connection) says so in `error`.
            case "task_complete":
                let failed = payload["error"] != nil && !(payload["error"] is NSNull)
                set(failed ? AgentStatus.failed : AgentStatus.done, at: date)
            case "turn_aborted": set(.stopped, at: date)
            case "error": set(.failed, at: date)
            case "user_message":
                guard let message = AgentNames.oneLine(payload["message"] as? String) else { return false }
                lastMessage = message
            default: return false
            }
            return true
        case .call:
            guard status == .working else { return false }
            step = Self.step(payload)
            return true
        case .userMessage:
            // Instructions and context Codex adds as user messages start with a tag or a heading.
            let text = (payload["content"] as? [[String: Any]])?.first { $0["type"] as? String == "input_text" }?["text"] as? String
            guard let message = AgentNames.oneLine(text) else { return false }
            lastMessage = message
            return true
        }
    }

    private enum LineKind {
        case meta, event(String), call, userMessage
    }

    /// Its nickname and the last part of its path ("/root/kimi_qwen_signals" → "kimi qwen signals").
    static func subagentTitle(_ spawn: [String: Any]) -> String? {
        let task = (spawn["agent_path"] as? String).map { ($0 as NSString).lastPathComponent }
            .flatMap { $0.isEmpty || $0 == "root" || $0 == "/" ? nil : $0.replacing("_", with: " ") }
        let parts = [spawn["agent_nickname"] as? String, task].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private mutating func set(_ value: AgentStatus, at date: Date) {
        status = value
        statusAt = date
        if value != .working { step = nil }
    }

    private static func step(_ payload: [String: Any]) -> String? {
        let name = payload["name"] as? String ?? (payload["type"] as? String == "local_shell_call" ? "shell" : "tool")
        var input: [String: Any] = [:]
        if let arguments = payload["arguments"] as? String,
           let decoded = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any] {
            input = decoded
        } else if let action = payload["action"] as? [String: Any] {
            input = action
        } else if let raw = payload["input"] as? String {
            input = ["input": raw, "command": raw]
        }
        // Code-mode calls carry a title, or run a command from inside a script.
        if let title = input["title"] as? String, !title.isEmpty { return title }
        if name == "exec", let raw = input["input"] as? String {
            if let command = raw.firstMatch(of: /cmd:\s*"([^"]{1,80})"/)?.1 {
                return AgentSteps.step(tool: "shell", input: ["command": String(command)])
            }
            return String(localized: "Running code", comment: "Agent step")
        }
        return AgentSteps.step(tool: name, input: input)
    }

    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let whole = ISO8601DateFormatter()

    static func date(_ text: String) -> Date? {
        if let parsed = parseISO8601(text) { return parsed }
        return fractional.date(from: text) ?? whole.date(from: text)
    }

    /// Fast zero-allocation parser for standard `YYYY-MM-DDTHH:MM:SS[.frac](Z|±HH:MM)` timestamps.
    private static func parseISO8601(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        let n = bytes.count
        guard n >= 20, bytes[4] == 45, bytes[7] == 45, (bytes[10] == 84 || bytes[10] == 116),
              bytes[13] == 58, bytes[16] == 58 else { return nil }
        func digits(_ start: Int, _ count: Int) -> Int? {
            var value = 0
            for i in start..<(start + count) {
                let d = Int(bytes[i]) - 48
                guard (0...9).contains(d) else { return nil }
                value = value * 10 + d
            }
            return value
        }
        guard let year = digits(0, 4), let month = digits(5, 2), let day = digits(8, 2),
              let hour = digits(11, 2), let minute = digits(14, 2), let second = digits(17, 2),
              (1...12).contains(month), (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else {
            return nil
        }
        let isLeap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let maxDay = [0, 31, isLeap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month]
        guard (1...maxDay).contains(day) else { return nil }
        var i = 19
        var fraction = 0.0
        if i < n, bytes[i] == 46 {
            i += 1
            var scale = 0.1
            var fracDigits = 0
            while i < n, bytes[i] >= 48, bytes[i] <= 57 {
                fraction += Double(bytes[i] - 48) * scale
                scale *= 0.1
                fracDigits += 1
                i += 1
            }
            guard fracDigits > 0 else { return nil }
        }
        var tzOffset = 0
        guard i < n else { return nil }
        if bytes[i] == 90 || bytes[i] == 122 {
            guard i + 1 == n else { return nil }
        } else if bytes[i] == 43 || bytes[i] == 45 {
            let sign = bytes[i] == 43 ? 1 : -1
            guard i + 6 == n, bytes[i + 3] == 58,
                  let tzH = digits(i + 1, 2), let tzM = digits(i + 4, 2),
                  (0...23).contains(tzH), (0...59).contains(tzM) else { return nil }
            tzOffset = sign * (tzH * 3600 + tzM * 60)
        } else {
            return nil
        }
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        let seconds = Double(days) * 86_400 + Double(hour * 3600 + minute * 60 + second - tzOffset) + fraction
        return Date(timeIntervalSince1970: seconds)
    }

    /// The app a rollout's thread runs in, by its originator (CLI threads are found through hooks).
    var hostBundleID: String? {
        switch originator {
        case "Codex Desktop": "com.openai.codex"
        case "T3 Code": "com.t3tools.t3code"
        case "codex_vscode": "com.microsoft.VSCode"
        default: nil
        }
    }
}

/// Codex keeps a thread list in `state_<n>.sqlite`; its `name` is the thread's title. (Its `title` is
/// only the first message until then, so it's never used.) Read once per new thread, read-only (Codex may
/// be writing; SQLite lets readers in alongside).
enum CodexThreadTitles {
    static func title(folder: URL, threadID: String) -> String? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        // The newest schema: state_5.sqlite beats state_4.sqlite.
        guard let file = names.filter({ $0.hasPrefix("state_") && $0.hasSuffix(".sqlite") })
            .max(by: { $0.localizedStandardCompare($1) == .orderedAscending }) else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(folder.appending(path: file).path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            sqlite3_close_v2(db)
            return nil
        }
        defer { sqlite3_close_v2(db) }
        sqlite3_busy_timeout(db, 200)
        var statement: OpaquePointer?
        // Older schemas have no name: only the first message.
        guard sqlite3_prepare_v2(db, "SELECT name FROM threads WHERE id = ?", -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, threadID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(statement) == SQLITE_ROW, let raw = sqlite3_column_text(statement, 0) else { return nil }
        let title = String(cString: raw).split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !title.isEmpty, !title.hasPrefix("<"), !title.hasPrefix("#") else { return nil }
        return title.count > 60 ? String(title.prefix(59)) + "…" : title
    }
}
