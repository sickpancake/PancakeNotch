import Foundation
import Stats
import Testing
@testable import AgentsCore

struct UsageCheckpointTests {
    @Test func scanUsesCheckpointsAcrossBatchesAndSkipsOldFiles() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let sessions = folder.appending(path: "sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let stats = StatsStore(url: nil)
        let ledger = UsageLedger(stats: stats)
        let account = UsageLedger.Account(id: "codex", tool: .codex, folder: folder)
        let now = Date()
        for index in 0...256 {
            let file = sessions.appending(path: "rollout-\(index)'s.jsonl")
            try Data("a\nb\n".utf8).write(to: file)
        }
        let old = sessions.appending(path: "rollout-old.jsonl")
        try Data("a\nb\n".utf8).write(to: old)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-91 * 86_400)], ofItemAtPath: old.path)
        stats.recordAIUsage([], file: old.path, progress: AIFileProgress(size: 2, offset: 2))

        // Use the paths returned by enumeration, which can resolve the macOS temp directory's symlink.
        let files = ledger.unread([account], now: now)
        #expect(files.count == 257)
        for file in files {
            stats.recordAIUsage([], file: file.url.path,
                                progress: AIFileProgress(size: 4, offset: 2, state: file.url.lastPathComponent))
        }
        let unread = ledger.unread([account], now: now)
        #expect(unread.count == 257)
        for file in unread {
            #expect(file.size == 4 && file.start == 2 && file.state == file.url.lastPathComponent)
        }

        ledger.cancelled.withLock { $0 = true }
        #expect(ledger.unread([account], now: now).isEmpty)
    }

    @Test func incrementalScanMatchesFullScanAcrossCodexRootsNestedClaudeSymlinksAndSplitLines() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let realCodex = root.appending(path: "real-codex")
        let linkCodex = root.appending(path: "link-codex")
        let sessions = realCodex.appending(path: "sessions")
        let archived = realCodex.appending(path: "archived_sessions")
        let claude = root.appending(path: "claude")
        let nestedClaude = claude.appending(path: "projects/repo/sub")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archived, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: nestedClaude, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkCodex, withDestinationURL: realCodex)

        let now = Date()
        let iso = ISO8601DateFormatter().string(from: now)
        let claudeLine = #"{"type":"assistant","timestamp":"\#(iso)","message":{"id":"m1","model":"claude-sonnet-4-6","usage":{"input_tokens":100,"output_tokens":50}}}"# + "\n"
        let claudeFile = nestedClaude.appending(path: "session.jsonl")
        let splitAt = claudeLine.index(claudeLine.startIndex, offsetBy: 40)
        // Write only the first half of a JSONL line first, then finish it later.
        try Data(claudeLine[..<splitAt].utf8).write(to: claudeFile)

        let activeRollout = sessions.appending(path: "rollout-1.jsonl")
        let archivedRollout = archived.appending(path: "rollout-2.jsonl")
        let ignoredCodex = sessions.appending(path: "notes.jsonl")
        let codexLine = #"{"timestamp":"\#(iso)","type":"session_meta","payload":{"id":"t1"}}"# + "\n"
            + #"{"timestamp":"\#(iso)","type":"turn_context","payload":{"model":"gpt-5.4"}}"# + "\n"
            + #"{"timestamp":"\#(iso)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":200,"cached_input_tokens":0,"output_tokens":40}}}}"# + "\n"
        try Data(codexLine.utf8).write(to: activeRollout)
        try Data(codexLine.replacingOccurrences(of: "t1", with: "t2").utf8).write(to: archivedRollout)
        try Data(codexLine.utf8).write(to: ignoredCodex)

        let accounts = [
            UsageLedger.Account(id: "claude", tool: .claude, folder: claude),
            UsageLedger.Account(id: "codex", tool: .codex, folder: linkCodex),
        ]
        let stats = StatsStore(url: nil)
        let ledger = UsageLedger(stats: stats)

        // Feed canonical FSEvents-style paths (resolved symlinks + duplicates + non-rollout + missing renamed source).
        let changed = [
            claudeFile.resolvingSymlinksInPath().path,
            claudeFile.resolvingSymlinksInPath().path,
            activeRollout.resolvingSymlinksInPath().path,
            archivedRollout.resolvingSymlinksInPath().path,
            ignoredCodex.resolvingSymlinksInPath().path,
            sessions.appending(path: "rollout-gone.jsonl").path,
        ]
        let firstBatch = ledger.unread(accounts, changedPaths: changed, now: now)
        #expect(firstBatch.count == 3)
        for file in firstBatch { ledger.read(file, now: now) }

        // Complete the split Claude line and re-scan only that changed path.
        let handle = try FileHandle(forWritingTo: claudeFile)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(claudeLine[splitAt...].utf8))
        try handle.close()
        let secondBatch = ledger.unread(accounts, changedPaths: [claudeFile.resolvingSymlinksInPath().path], now: now)
        #expect(secondBatch.count == 1)
        for file in secondBatch { ledger.read(file, now: now) }

        // Checkpoints match full-scan keys, so a subsequent full scan finds nothing unread.
        #expect(ledger.unread(accounts, now: now).isEmpty)

        // Totals match a fresh authoritative full scan over the exact same files.
        let fullStats = StatsStore(url: nil)
        let fullLedger = UsageLedger(stats: fullStats)
        for file in fullLedger.unread(accounts, now: now) { fullLedger.read(file, now: now) }

        let incrementalTotals = await stats.aiTotals(accounts: ["claude", "codex"], days: 7, now: now)
        let fullTotals = await fullStats.aiTotals(accounts: ["claude", "codex"], days: 7, now: now)
        #expect(incrementalTotals == fullTotals)
        #expect(!incrementalTotals.isEmpty)
    }
}
