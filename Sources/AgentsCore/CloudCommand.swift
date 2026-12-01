import Foundation
import os

/// Runs a coding service's own command-line tool for a moment (issue #55): `codex cloud list` for Codex
/// cloud, `gh agent-task list` and `gh pr checks` for GitHub. Each tool uses its own sign-in, so
/// PancakeNotch never sees a token. Blocking, so it runs on a background queue.
enum CloudCommand {
    /// How long a tool gets to answer before it's stopped.
    static let timeout: TimeInterval = 20

    /// What a run gives back: its exit status and what it printed.
    struct Output: Equatable, Sendable {
        var status: Int32
        var data: Data
        /// The start of what it printed as errors: tells a tool that's too old from one that's signed out.
        var message = ""
    }

    enum Program: String, Sendable {
        case gh, codex
    }

    /// Runs `program` with `arguments`; nil when the program isn't installed or couldn't start.
    typealias Run = @Sendable (Program, [String]) async -> Output?

    static let live: Run = { program, arguments in
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: run(program, arguments))
            }
        }
    }

    private static func run(_ program: Program, _ arguments: [String]) -> Output? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let binary = binary(program, home: home) else { return nil }
        // A clean environment: only what the tool needs to find its sign-in, and its own folder
        // first so a tool that was found off the usual paths finds what it was installed with.
        let path = "\(binary.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return launch(binary, arguments, environment: ["HOME": home.path, "PATH": path, "GH_PROMPT_DISABLED": "1", "NO_COLOR": "1", "GH_NO_UPDATE_NOTIFIER": "1"])
    }

    /// Runs `binary` to its end or `timeout`; nil when it couldn't start.
    static func launch(_ binary: URL, _ arguments: [String], environment: [String: String], timeout: TimeInterval = timeout) -> Output? {
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.environment = environment
        let output = Pipe(), errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        // What it says went wrong, read as it comes so a chatty tool never blocks; a little is enough.
        let said = OSAllocatedUnfairLock(initialState: Data())
        errors.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil } else { said.withLock { if $0.count < 4096 { $0.append(chunk.prefix(4096)) } } }
        }
        do { try process.run() } catch {
            errors.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { [weak process] in
            if process?.isRunning == true { process?.terminate() }
        }
        var data = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
            // The answers are a few KB: far more isn't one.
            if data.count > 4 * 1024 * 1024 { process.terminate(); break }
        }
        process.waitUntilExit()
        errors.fileHandleForReading.readabilityHandler = nil
        return Output(status: process.terminationStatus, data: data, message: String(decoding: said.withLock { $0 }, as: UTF8.self))
    }

    /// The tool's program. Codex: a command-line install, then the one inside its app. `gh`: where
    /// it's usually installed, then wherever the user's own shell finds it, since an app started
    /// from the Dock doesn't get the shell's PATH (Nix, mise, asdf, MacPorts, a folder of one's own).
    static func binary(_ program: Program, home: URL) -> URL? {
        switch program {
        case .codex:
            return CodexLimitsRequest.binary(home: home)
        case .gh:
            if let found = ghFolders(home: home).lazy.map({ URL(fileURLWithPath: $0).appending(path: "gh") }).first(where: isExecutable) { return found }
            if let known = shellFound.withLock({ $0 }), isExecutable(known) { return known }
            let found = askShell(for: "gh", home: home)
            shellFound.withLock { $0 = found }
            return found
        }
    }

    static func ghFolders(home: URL) -> [String] {
        ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/run/current-system/sw/bin", "/nix/var/nix/profiles/default/bin", "/usr/bin"]
            + [".local/bin", "bin", ".nix-profile/bin", ".local/share/mise/shims", ".asdf/shims", ".local/share/aquaproj-aqua/bin", "go/bin"]
                .map { home.appending(path: $0).path }
    }

    private static func isExecutable(_ url: URL) -> Bool { FileManager.default.isExecutableFile(atPath: url.path) }

    /// What the shell found last time, so it's only asked again when that's gone.
    private static let shellFound = OSAllocatedUnfairLock<URL?>(initialState: nil)

    /// Asks the user's login shell where `tool` is, the way Terminal would find it. Only the name of
    /// a tool of PancakeNotch's own choosing goes in the command, never anything from outside.
    static func askShell(for tool: String, home: URL, shell: String? = nil) -> URL? {
        let shell = shell ?? getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) } ?? "/bin/zsh"
        guard isExecutable(URL(fileURLWithPath: shell)) else { return nil }
        // Login and interactive, so both kinds of profile (.zprofile and .zshrc) get to set PATH.
        let environment = ["HOME": home.path, "USER": NSUserName(), "SHELL": shell, "TERM": "dumb", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        guard let output = launch(URL(fileURLWithPath: shell), ["-l", "-i", "-c", "command -v \(tool)"], environment: environment, timeout: 5) else { return nil }
        // A profile may print things of its own: the answer is the last line that is a program.
        return String(decoding: output.data, as: UTF8.self).split(whereSeparator: \.isNewline).reversed().lazy
            .map { URL(fileURLWithPath: String($0).trimmingCharacters(in: .whitespaces)) }
            .first { $0.path.hasPrefix("/") && $0.lastPathComponent == tool && isExecutable($0) }
    }
}
