import Foundation
import os
import Stats

/// A token count from decoded JSON: 0 when it's missing, -1 when it isn't a whole number from 0 to a
/// trillion. No real message comes near that, and the cap keeps every sum of counts far from overflowing.
private struct TokenCount: Decodable, Sendable {
    let value: Int64
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { value = 0; return }
        if (try? container.decode(Bool.self)) != nil { value = -1; return }
        if let int = try? container.decode(Int64.self) {
            value = (0...1_000_000_000_000).contains(int) ? int : -1
        } else if let double = try? container.decode(Double.self), double.isFinite,
                  double.rounded(.towardZero) == double, double >= 0, double <= 1_000_000_000_000 {
            value = Int64(double)
        } else {
            value = -1
        }
    }
}

/// Token counts from Claude Code's transcripts (`projects/**/*.jsonl`): one record per assistant message
/// (ADR-0037). Claude writes a message once per content block, each time with the same ID and usage;
/// the ledger keeps one. Only the counts, the model's name and the time are taken.
enum ClaudeUsageLog {
    private static let usageMark = Array(#""usage""#.utf8)
    private static let assistantMark = Array(#""type":"assistant""#.utf8)
    private static let decoder = JSONDecoder()

    private struct Line: Decodable, Sendable {
        struct Split: Decodable, Sendable {
            let ephemeral_1h_input_tokens: TokenCount?
            let ephemeral_5m_input_tokens: TokenCount?
        }
        struct Usage: Decodable, Sendable {
            let input_tokens: TokenCount?
            let output_tokens: TokenCount?
            let cache_read_input_tokens: TokenCount?
            let cache_creation_input_tokens: TokenCount?
            let cache_creation: Lossy<Split>?
            let speed: Lossy<String>?
        }
        struct Message: Decodable, Sendable {
            let id: Lossy<String>?
            let model: Lossy<String>?
            let usage: Lossy<Usage>?
        }
        let type: Lossy<String>?
        let timestamp: Lossy<String>?
        let requestId: Lossy<String>?
        let message: Lossy<Message>?
    }

    static func record(_ line: Data, account: String) -> AIUsageRecord? {
        guard line.contains(usageMark), line.contains(assistantMark),
              let decoded = try? decoder.decode(Line.self, from: line),
              decoded.type?.value == "assistant",
              let message = decoded.message?.value,
              let usage = message.usage?.value,
              // "<synthetic>": a message Claude Code wrote itself, not the model.
              let model = message.model?.value, !model.hasPrefix("<"),
              let id = message.id?.value ?? decoded.requestId?.value,
              let date = decoded.timestamp?.value.flatMap(CodexRollout.date) else { return nil }
        let input = usage.input_tokens?.value ?? 0, output = usage.output_tokens?.value ?? 0
        let read = usage.cache_read_input_tokens?.value ?? 0, written = usage.cache_creation_input_tokens?.value ?? 0
        guard input >= 0, output >= 0, read >= 0, written >= 0, (input | output | read | written) > 0 else { return nil }
        // Writes kept for an hour cost more than the usual five minutes.
        let split = usage.cache_creation?.value
        let hour = split.map { $0.ephemeral_1h_input_tokens?.value ?? 0 } ?? 0
        let fiveMinutes = split.map { $0.ephemeral_5m_input_tokens?.value ?? 0 } ?? written
        guard hour >= 0, fiveMinutes >= 0 else { return nil }
        let cost = ModelPrices.claudeCost(model: model, input: input, output: output, cacheWrite5m: fiveMinutes,
                                          cacheWrite1h: hour, cacheRead: read, fast: usage.speed?.value == "fast")
        return AIUsageRecord(account: account, id: id, date: date, model: ModelPrices.normalized(model), input: input,
                             output: output, cacheWrite: written, cacheRead: read, cost: cost)
    }
}

/// Token counts from a Codex rollout. Its `token_count` events carry the thread's running total, so a
/// record is what one request added, named by the thread and the total it reached (the same request
/// read again, from an archived copy, is the same record). The running total is the reader's place,
/// saved with the file's progress.
struct CodexUsageLog: Codable, Equatable {
    var thread: String?
    var model: String?
    var input: Int64 = 0
    var cached: Int64 = 0
    var output: Int64 = 0
    var total: Int64 = 0

    init() {}

    init(state: String) {
        self = (try? JSONDecoder().decode(Self.self, from: Data(state.utf8))) ?? Self()
    }

    var state: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private enum LineKind {
        case session, context, tokens
    }

    private static let prefixLength = 200
    private static let sessionMark = Array(#""type":"session_meta""#.utf8)
    private static let contextMark = Array(#""type":"turn_context""#.utf8)
    private static let eventMark = Array(#""type":"event_msg""#.utf8)
    private static let tokenCountMark = Array(#""token_count""#.utf8)
    private static let decoder = JSONDecoder()

    private struct SessionLine: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let id: Lossy<String>?; let session_id: Lossy<String>? }
        let payload: Lossy<Payload>?
    }

    private struct ContextLine: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let model: Lossy<String>? }
        let payload: Lossy<Payload>?
    }

    private struct TokenLine: Decodable, Sendable {
        struct Totals: Decodable, Sendable {
            let input_tokens: TokenCount?
            let cached_input_tokens: TokenCount?
            let output_tokens: TokenCount?
            let total_tokens: TokenCount?
        }
        struct Last: Decodable, Sendable { let input_tokens: TokenCount? }
        struct Info: Decodable, Sendable {
            let total_token_usage: Lossy<Totals>?
            let last_token_usage: Lossy<Last>?
        }
        struct Payload: Decodable, Sendable { let info: Lossy<Info>? }
        let timestamp: Lossy<String>?
        let payload: Lossy<Payload>?
    }

    static var spanningLineFilter: (length: Int, accepts: (Data) -> Bool) {
        (prefixLength, { lineKind($0) != nil })
    }

    private static func lineKind(_ prefix: Data) -> LineKind? {
        if prefix.contains(eventMark), prefix.contains(tokenCountMark) { return .tokens }
        if prefix.contains(contextMark) { return .context }
        if prefix.contains(sessionMark) { return .session }
        return nil
    }

    /// - Parameter fallbackThread: the thread ID in the file's name, for a file whose first line went missing.
    mutating func record(_ line: Data, account: String, fallbackThread: String) -> AIUsageRecord? {
        switch Self.lineKind(line.prefix(Self.prefixLength)) {
        case .session:
            if thread == nil, let payload = (try? Self.decoder.decode(SessionLine.self, from: line))?.payload?.value {
                thread = payload.id?.value ?? payload.session_id?.value
            }
            return nil
        case .context:
            if let name = (try? Self.decoder.decode(ContextLine.self, from: line))?.payload?.value?.model?.value { model = name }
            return nil
        case .tokens: break
        case nil: return nil
        }
        guard let decoded = try? Self.decoder.decode(TokenLine.self, from: line),
              let info = decoded.payload?.value?.info?.value,
              let totals = info.total_token_usage?.value else { return nil }
        let new = (input: totals.input_tokens?.value ?? 0, cached: totals.cached_input_tokens?.value ?? 0,
                   output: totals.output_tokens?.value ?? 0, total: totals.total_tokens?.value ?? 0)
        guard new.input >= 0, new.cached >= 0, new.output >= 0, new.total >= 0,
              input >= 0, cached >= 0, output >= 0, total >= 0 else { return nil }
        defer { (input, cached, output, total) = (new.input, new.cached, new.output, new.total) }
        // The same total again (a limits-only update), or a total that went down (start over from it).
        guard new.total > total, let date = decoded.timestamp?.value.flatMap(CodexRollout.date) else { return nil }
        let addedInput = max(0, new.input - input), addedCached = min(addedInput, max(0, new.cached - cached))
        let addedOutput = max(0, new.output - output)
        let fresh = addedInput - addedCached
        let prompt = info.last_token_usage?.value?.input_tokens?.value ?? 0
        let cost = model.flatMap { ModelPrices.codexCost(model: $0, input: fresh, cached: addedCached, output: addedOutput, prompt: prompt) }
        return AIUsageRecord(account: account, id: "\(thread ?? fallbackThread):\(new.total)", date: date,
                             model: model.map(ModelPrices.normalized) ?? "codex", input: fresh, output: addedOutput,
                             cacheWrite: 0, cacheRead: addedCached, cost: cost)
    }

    /// "rollout-2026-10-17T19-41-40-0199….jsonl" → "0199…" (the thread's UUID).
    static func thread(inFileName name: String) -> String {
        let base = name.hasSuffix(".jsonl") ? String(name.dropLast(6)) : name
        return base.count > 36 ? String(base.suffix(36)) : base
    }
}

/// Codex's plan limits, from the newest rollouts' last `token_count` lines.
enum CodexLimitsLog {
    /// The newest limits in the account's most recently written rollouts.
    static func latest(in folder: URL, files: Int = 4) -> CodexRateLimits? {
        newestRollouts(in: folder.appending(path: "sessions"), count: files).compactMap(read)
            .max { $0.seenAt < $1.seenAt }
    }

    /// The last limits in one rollout's last 256 KB.
    static func read(_ url: URL) -> CodexRateLimits? {
        for line in (JSONLines.tail(of: url, bytes: 256 * 1024) ?? []).reversed()
        where line.contains(#""token_count""#) && line.contains(#""rate_limits""#) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let limits = (object["payload"] as? [String: Any])?["rate_limits"] as? [String: Any],
                  let date = (object["timestamp"] as? String).flatMap(CodexRollout.date),
                  let found = CodexRateLimits(limits, at: date) else { continue }
            return found
        }
        return nil
    }

    /// `sessions/YYYY/MM/DD/rollout-*.jsonl`, newest day first, then newest written first.
    static func newestRollouts(in sessions: URL, count: Int) -> [URL] {
        let fm = FileManager.default
        func children(_ url: URL) -> [URL] {
            ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.allSatisfy(\.isNumber) }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        var found: [URL] = []
        for year in children(sessions) {
            for month in children(year) {
                for day in children(month) {
                    let files = ((try? fm.contentsOfDirectory(at: day, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                        .filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
                        .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
                        .sorted { $0.1 > $1.1 }
                    found += files.map(\.0)
                    if found.count >= count { return Array(found.prefix(count)) }
                }
            }
        }
        return found
    }
}

/// Reads the token history out of the tools' logs into the statistics file, from where each file's last
/// read stopped, so a file is only ever read once (ADR-0037). Only touched on the usage queue.
final class UsageLedger: @unchecked Sendable {
    struct Account: Sendable {
        let id: String
        let tool: AgentTool
        let folder: URL
    }

    struct LogFile: Sendable {
        let url: URL
        let account: Account
        let size: UInt64
        let start: UInt64
        let state: String

        var unread: UInt64 { size - start }
    }

    private let stats: StatsStore
    /// Set from the main actor to stop a long first read early (AI Usage was switched off).
    let cancelled = OSAllocatedUnfairLock(initialState: false)
    private let discardedBefore = OSAllocatedUnfairLock<Date?>(initialState: nil)

    init(stats: StatsStore) {
        self.stats = stats
    }

    /// The user cleared Statistics during an import. Finish advancing file offsets, but keep only
    /// requests made after that click. The lock orders each batch before or after the database clear.
    func discardHistory(before date: Date) {
        discardedBefore.withLock { $0 = date }
    }

    /// The log files with something unread. Files untouched for longer than the history is kept are skipped.
    func unread(_ accounts: [Account], now: Date = .now) -> [LogFile] {
        let oldest = now.addingTimeInterval(-Double(StatsStore.retentionDays) * 86_400)
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        var files: [LogFile] = []
        var batch: [(url: URL, path: String, account: Account, size: UInt64)] = []
        func appendUnread() {
            guard !batch.isEmpty else { return }
            let progress = stats.aiFileProgress(for: batch.map(\.path))
            for file in batch {
                // If a file was shortened past its offset, start from the beginning again.
                let saved = progress[file.path].flatMap { $0.offset <= file.size ? $0 : nil }
                let start = saved?.offset ?? 0
                guard start < file.size else { continue }
                files.append(LogFile(url: file.url, account: file.account, size: file.size, start: start, state: saved?.state ?? ""))
            }
            batch.removeAll(keepingCapacity: true)
        }
        for account in accounts {
            let roots = account.tool == .claude ? ["projects"] : ["sessions", "archived_sessions"]
            for root in roots {
                guard let walker = FileManager.default.enumerator(at: account.folder.appending(path: root),
                                                                  includingPropertiesForKeys: keys,
                                                                  options: [.skipsHiddenFiles]) else { continue }
                for case let url as URL in walker where url.pathExtension == "jsonl" {
                    guard !cancelled.withLock({ $0 }) else { return [] }
                    guard account.tool == .claude || url.lastPathComponent.hasPrefix("rollout-"),
                          let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                          let size = values.fileSize.map(UInt64.init), size > 0, (values.contentModificationDate ?? now) >= oldest
                    else { continue }
                    batch.append((url, url.path, account, size))
                    if batch.count == StatsStore.aiFileProgressBatchSize { appendUnread() }
                }
            }
        }
        appendUnread()
        return files
    }

    /// Checks only `changedPaths` that fall under `accounts`' log roots, without walking the full directory tree.
    func unread(_ accounts: [Account], changedPaths: [String], now: Date = .now) -> [LogFile] {
        guard !accounts.isEmpty, !changedPaths.isEmpty else { return [] }
        let oldest = now.addingTimeInterval(-Double(StatsStore.retentionDays) * 86_400)
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]

        struct Root {
            let account: Account
            let canonicalPrefix: String
        }
        var roots: [Root] = []
        for account in accounts {
            let subdirs = account.tool == .claude ? ["projects"] : ["sessions", "archived_sessions"]
            for subdir in subdirs {
                let canonical = Self.canonicalPath(account.folder.appending(path: subdir).path)
                let prefix = canonical.hasSuffix("/") ? canonical : canonical + "/"
                roots.append(Root(account: account, canonicalPrefix: prefix))
            }
        }
        // Match the most specific root first if one account folder nests under another.
        roots.sort { $0.canonicalPrefix.count > $1.canonicalPrefix.count }

        var files: [LogFile] = []
        var batch: [(url: URL, path: String, account: Account, size: UInt64)] = []
        var seen: Set<String> = []
        func appendUnread() {
            guard !batch.isEmpty else { return }
            let progress = stats.aiFileProgress(for: batch.map(\.path))
            for file in batch {
                let saved = progress[file.path].flatMap { $0.offset <= file.size ? $0 : nil }
                let start = saved?.offset ?? 0
                guard start < file.size else { continue }
                files.append(LogFile(url: file.url, account: file.account, size: file.size, start: start, state: saved?.state ?? ""))
            }
            batch.removeAll(keepingCapacity: true)
        }

        for rawPath in changedPaths {
            guard !cancelled.withLock({ $0 }) else { return [] }
            let key = Self.canonicalPath(rawPath)
            let url = URL(fileURLWithPath: key)
            guard url.pathExtension == "jsonl",
                  let root = roots.first(where: { key.hasPrefix($0.canonicalPrefix) }),
                  seen.insert(key).inserted,
                  root.account.tool == .claude || url.lastPathComponent.hasPrefix("rollout-"),
                  let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let size = values.fileSize.map(UInt64.init), size > 0, (values.contentModificationDate ?? now) >= oldest
            else { continue }
            batch.append((url, key, root.account, size))
            if batch.count == StatsStore.aiFileProgressBatchSize { appendUnread() }
        }
        appendUnread()
        return files
    }

    /// Resolves symlinks with `realpath` so paths match `FileManager.enumerator` (including `/private/var`).
    private static func canonicalPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else {
            return URL(fileURLWithPath: path).standardizedFileURL.path
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Reads a file's new lines and saves its records with where reading stopped. Returns whether any usage row changed.
    @discardableResult
    func read(_ file: LogFile, now: Date = .now) -> Bool {
        let oldest = now.addingTimeInterval(-Double(StatsStore.retentionDays) * 86_400)
        var records: [String: AIUsageRecord] = [:]
        var codex = file.account.tool == .codex ? CodexUsageLog(state: file.state) : nil
        let fallback = CodexUsageLog.thread(inFileName: file.url.lastPathComponent)
        let outcome = OSAllocatedUnfairLock<AIUsageWriteResult>(initialState: .failed)
        var usageChanged = false
        func flush(_ next: AIFileProgress) -> Bool {
            let batch = Array(records.values)
            discardedBefore.withLock { cutoff in
                let kept = batch.filter { record in cutoff.map { record.date >= $0 } ?? true }
                stats.recordAIUsage(kept, file: file.url.path, progress: next) { result in
                    outcome.withLock { $0 = result }
                }
            }
            // Bound both this batch and the database's pending writes during a large first import.
            stats.waitForWrites()
            records.removeAll(keepingCapacity: true)
            let result = outcome.withLock { $0 }
            if result == .changed { usageChanged = true }
            return result != .failed
        }
        let initial = AIFileProgress(size: file.size, offset: file.start, state: file.state)
        var failed = false
        let offset = JSONLines.read(file.url, from: file.start,
                                    spanningLineFilter: codex == nil ? nil : CodexUsageLog.spanningLineFilter,
                                    shouldContinue: { !failed && !self.cancelled.withLock { $0 } }) { line in
            let record = codex != nil
                ? codex?.record(line, account: file.account.id, fallbackThread: fallback)
                : ClaudeUsageLog.record(line, account: file.account.id)
            if let record, record.date >= oldest, record.output >= records[record.id]?.output ?? -1 {
                records[record.id] = record
            }
            if records.count >= 256 { failed = !flush(initial) }
        }
        guard !failed else { return usageChanged }
        let next = AIFileProgress(size: file.size, offset: offset, state: codex?.state ?? "")
        _ = flush(next)
        return usageChanged
    }
}

extension Data {
    /// Whether these bytes appear anywhere in the data (a quick look before decoding a line).
    func contains(_ needle: [UInt8]) -> Bool {
        guard !isEmpty, !needle.isEmpty, needle.count <= count else { return false }
        return withUnsafeBytes { haystack in
            needle.withUnsafeBytes { memmem(haystack.baseAddress, haystack.count, $0.baseAddress, $0.count) != nil }
        }
    }
}
