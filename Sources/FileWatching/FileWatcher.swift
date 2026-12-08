import CoreServices
import Foundation

/// One FSEvents delivery from `FolderWatcher`.
public struct FolderEventBatch: Sendable {
    public let paths: [String]
    /// True when FSEvents dropped events, wrapped, or a watched root changed: fall back to a full scan.
    public let needsFullScan: Bool

    public init(paths: [String], needsFullScan: Bool = false) {
        self.paths = paths
        self.needsFullScan = needsFullScan
    }
}

/// Calls back when files change under some folders (FSEvents). macOS gathers changes for `latency`
/// seconds and reports them in one batch, so a busy agent writing its log many times a second wakes
/// PancakeNotch at most once per `latency`. Nothing runs while nothing changes. The stream keeps the
/// watcher alive until `stop()`.
public final class FolderWatcher: @unchecked Sendable {
    private static let fullScanFlags: FSEventStreamEventFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagMustScanSubDirs
        | kFSEventStreamEventFlagUserDropped
        | kFSEventStreamEventFlagKernelDropped
        | kFSEventStreamEventFlagEventIdsWrapped
        | kFSEventStreamEventFlagRootChanged
        | kFSEventStreamEventFlagMount
        | kFSEventStreamEventFlagUnmount
    )

    private var stream: FSEventStreamRef?
    private var info: UnsafeMutableRawPointer?
    private let queue: DispatchQueue
    private let onBatch: @Sendable (FolderEventBatch) -> Void

    /// - Parameter onChange: the changed paths, on `queue`.
    public convenience init?(paths: [String], latency: TimeInterval, queue: DispatchQueue, onChange: @escaping @Sendable ([String]) -> Void) {
        self.init(paths: paths, latency: latency, queue: queue, onBatch: { onChange($0.paths) })
    }

    /// - Parameter onBatch: the changed paths and whether FSEvents signaled a rescan, on `queue`.
    public init?(paths: [String], latency: TimeInterval, queue: DispatchQueue, onBatch: @escaping @Sendable (FolderEventBatch) -> Void) {
        // A new account may not have its sessions/projects directory yet. Watch its nearest existing
        // parent so creating the directory and the first log still reaches the same stream.
        let existing = Array(Set(paths.map { path in
            var folder = URL(fileURLWithPath: path)
            while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" {
                folder.deleteLastPathComponent()
            }
            return folder.path
        }.filter { $0 != "/" }))
        guard !existing.isEmpty else { return nil }
        self.queue = queue
        self.onBatch = onBatch
        let info = Unmanaged.passRetained(self).toOpaque()
        var context = FSEventStreamContext(version: 0, info: info,
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, eventFlags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var needsFullScan = false
            for index in 0..<count where (eventFlags[index] & FolderWatcher.fullScanFlags) != 0 {
                needsFullScan = true
                break
            }
            watcher.onBatch(FolderEventBatch(paths: Array(list.prefix(count)), needsFullScan: needsFullScan))
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, existing as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        else {
            Unmanaged<FolderWatcher>.fromOpaque(info).release()
            return nil
        }
        self.stream = stream
        self.info = info
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    /// Call once, on `queue` or while no callback can be running; the watcher goes away afterwards.
    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        if let info { Unmanaged<FolderWatcher>.fromOpaque(info).release() }
        info = nil
    }
}

/// Calls back when one file is written, replaced or deleted (a kqueue vnode source): for files outside
/// any folder worth watching, like `~/.claude.json` in the home folder. A file replaced by an atomic
/// save is followed to its new copy.
public final class FileChangeWatcher: @unchecked Sendable {
    private let path: String
    private let queue: DispatchQueue
    private let onChange: @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var stopped = false

    public init(path: String, queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
        self.path = path
        self.queue = queue
        self.onChange = onChange
        queue.async { self.arm() }
    }

    private func arm() {
        source?.cancel()
        source = nil
        guard !stopped else { return }
        // Non-blocking: a path that turns out to be a pipe would otherwise hang this queue on open.
        let fd = open(path, O_EVTONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            // A first-use config may not exist yet. The parent directory tells us when it is created,
            // without a retry timer or a watch over everything below the user's home folder.
            let parent = open((path as NSString).deletingLastPathComponent, O_EVTONLY | O_NONBLOCK | O_CLOEXEC)
            guard parent >= 0 else { return }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: parent, eventMask: [.write], queue: queue)
            source.setEventHandler { [weak self] in
                self?.arm()
                self?.onChange()
            }
            source.setCancelHandler { close(parent) }
            self.source = source
            source.resume()
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: queue)
        source.setEventHandler { [weak self] in
            guard let self, let current = self.source else { return }
            let replaced = !current.data.isDisjoint(with: [.rename, .delete])
            self.onChange()
            // The old file went away (an atomic save): follow the new one.
            if replaced { self.arm() }
        }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
    }

    public func stop() {
        queue.async {
            self.stopped = true
            self.source?.cancel()
            self.source = nil
        }
    }
}

/// Calls back when something is added to, removed from or renamed in the folder each path would sit in:
/// the nearest folder above it that exists. For noticing a tool installed later (`/Applications/Devin.app`,
/// `~/.config/devin`) without polling and without watching everything below the home folder. Only the
/// folders themselves are watched, not what's inside them. Make a new one after a callback to follow
/// folders created meanwhile.
public final class FolderEntryWatcher: @unchecked Sendable {
    private let queue: DispatchQueue
    private var sources: [DispatchSourceFileSystemObject] = []

    public init(paths: [String], queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
        self.queue = queue
        let folders = Set(paths.map { path in
            var folder = URL(fileURLWithPath: path).deletingLastPathComponent()
            while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" {
                folder.deleteLastPathComponent()
            }
            return folder.path
        }.filter { $0 != "/" })
        queue.async {
            for folder in folders.sorted() {
                // Non-blocking, as above.
                let fd = open(folder, O_EVTONLY | O_NONBLOCK | O_CLOEXEC)
                guard fd >= 0 else { continue }
                let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: queue)
                source.setEventHandler(handler: onChange)
                source.setCancelHandler { close(fd) }
                self.sources.append(source)
                source.resume()
            }
        }
    }

    /// The folders being watched, for tests. Read on the watcher's queue.
    public var watchedCount: Int { queue.sync { sources.count } }

    public func stop() {
        queue.async {
            for source in self.sources { source.cancel() }
            self.sources = []
        }
    }
}
