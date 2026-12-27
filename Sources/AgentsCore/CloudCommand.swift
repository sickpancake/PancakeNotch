import Foundation
import os

/// Runs the GitHub CLI for a moment: coding-agent tasks and checks (issue #55), and GitHub's
/// pull requests and issues (issue #98). The CLI uses its own sign-in, so PancakeNotch never sees
/// a token. Blocking, so it runs on a background queue.
public enum CloudCommand {
    /// How long a tool gets to answer before it's stopped.
    public static let timeout: TimeInterval = 20

    /// What a run gives back: its exit status and what it printed.
    public struct Output: Equatable, Sendable {
        public var status: Int32
        public var data: Data
        /// The start of what it printed as errors: tells a tool that's too old from one that's signed out.
        public var message = ""

        public init(status: Int32, data: Data, message: String = "") {
            self.status = status
            self.data = data
            self.message = message
        }
    }

    public enum Program: String, Sendable {
        case gh
    }

    /// Runs `program` with `arguments`; nil when the program isn't installed or couldn't start.
    public typealias Run = @Sendable (Program, [String]) async -> Output?

    public static let live: Run = { program, arguments in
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
    public static func launch(_ binary: URL, _ arguments: [String], environment: [String: String], timeout: TimeInterval = timeout) -> Output? {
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
            // Read under the lock: the tool can exit in between, and its last words would be missed.
            let ended = said.withLock { data in
                let chunk = handle.availableData
                if data.count < 4096 { data.append(chunk.prefix(4096)) }
                return chunk.isEmpty
            }
            if ended { handle.readabilityHandler = nil }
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
        // What's left, without waiting: something it started can hold the pipe open after it exits.
        let message = said.withLock { data in
            var pipe = pollfd(fd: errors.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&pipe, 1, 0) > 0 else { return data }
            var rest = [UInt8](repeating: 0, count: 4096)
            let count = read(pipe.fd, &rest, rest.count)
            return count > 0 ? data + rest[..<count] : data
        }
        return Output(status: process.terminationStatus, data: data, message: String(decoding: message, as: UTF8.self))
    }

    /// Find the tool directly in supported install locations.
    public static func binary(_ program: Program, home: URL) -> URL? {
        switch program {
        case .gh: ghBinary(in: ghFolders(home: home))
        }
    }

    static func ghFolders(home: URL) -> [String] {
        ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/run/current-system/sw/bin", "/nix/var/nix/profiles/default/bin", "/usr/bin"]
            + [".homebrew/bin", ".local/bin", "bin", ".nix-profile/bin", ".local/share/mise/shims", ".asdf/shims", ".local/share/aquaproj-aqua/bin", "go/bin"]
                .map { home.appending(path: $0).path }
    }

    static func ghBinary(in folders: [String]) -> URL? {
        folders.lazy.map { URL(fileURLWithPath: $0).appending(path: "gh") }.first { candidate in
            let target = candidate.resolvingSymlinksInPath()
            return (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                && FileManager.default.isExecutableFile(atPath: target.path)
        }
    }
}
