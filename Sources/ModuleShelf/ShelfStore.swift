import Foundation
import Observation
import os

/// The Shelf's items, pinned ones first, then newest first, saved to `items.json` in the Shelf folder (ADR-0013).
///
/// Files are kept as bookmarks (references), so they follow moves and renames. Items the Shelf owns
/// (promised files, dropped image data, long text) live in `Files/<id>/` and are deleted with their item.
@MainActor
@Observable
public final class ShelfStore {
    public static let capacity = 20
    /// From this many items the notch shows the Shelf in its compact ear (ADR-0013).
    public static let nearlyFullCount = 15

    public private(set) var items: [ShelfItem] = []

    /// `~/Library/Application Support/PancakeNotch/Shelf`, or in testing builds `PANCAKENOTCH_SHELF_DIR`
    /// (tests, memory checks).
    public static var defaultDirectory: URL {
        #if PANCAKENOTCH_INTERNAL_TESTING
        if let path = ProcessInfo.processInfo.environment["PANCAKENOTCH_SHELF_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "PancakeNotch/Shelf", directoryHint: .isDirectory)
    }

    public let directory: URL
    /// Where owned files live: one subfolder per item.
    public var filesDirectory: URL { directory.appending(path: "Files", directoryHint: .isDirectory) }
    private var indexURL: URL { directory.appending(path: "items.json") }

    /// Called after every change (the module updates its "Full" ears).
    @ObservationIgnored public var onChange: (() -> Void)?
    /// Also told after every change: each Shelf showing this store (the real notch, and the live
    /// preview on the app window's Home), keyed by the Shelf.
    @ObservationIgnored private var observers: [ObjectIdentifier: () -> Void] = [:]
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let resolveBookmark: @Sendable (Data) -> ShelfBookmark.Resolution
    @ObservationIgnored private var inFlightResolve: InFlightResolve?
    /// The index couldn't be read nor set aside: its items' files would look orphaned.
    @ObservationIgnored private var keepsOrphanedFiles = false
    @ObservationIgnored private let logger = Logger(subsystem: "io.github.sickpancake.PancakeNotch", category: "shelf")

    private struct BookmarkInput: Equatable, Sendable {
        let id: UUID
        let bookmark: Data
    }

    private struct InFlightResolve {
        let inputs: [BookmarkInput]
        let task: Task<[(UUID, ShelfBookmark.Resolution)], Never>
    }

    /// Loads the saved items. Only reads our own JSON: no bookmark is resolved at launch, so macOS
    /// doesn't ask about Desktop/Documents access and unplugged drives can't stall startup.
    public init(directory: URL = ShelfStore.defaultDirectory, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory = directory
        self.now = now
        self.resolveBookmark = ShelfBookmark.resolve
        loadIndex()
    }

    init(
        directory: URL,
        now: @escaping @Sendable () -> Date = Date.init,
        resolveBookmark: @escaping @Sendable (Data) -> ShelfBookmark.Resolution
    ) {
        self.directory = directory
        self.now = now
        self.resolveBookmark = resolveBookmark
        loadIndex()
    }

    private func loadIndex() {
        do {
            let data = try Data(contentsOf: indexURL)
            items = Self.pinnedFirst(try JSONDecoder().decode([ShelfItem].self, from: data))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Only a genuinely missing index starts fresh. fileExists also returns false when
            // directory access is denied, so it can't safely distinguish these cases.
            return
        } catch {
            // Can't be read or decoded: kept aside rather than overwritten by the next save, and its
            // files are kept too.
            keepsOrphanedFiles = true
            try? preserveUnreadableIndex()
            logger.error("Shelf index unreadable, starting empty: \(error.localizedDescription, privacy: .private)")
        }
    }

    public var isFull: Bool { items.count >= Self.capacity }

    public var pinnedCount: Int { items.lazy.filter(\.isPinned).count }

    /// Pinned items first, each group keeping its order (the Shelf's "line" never shuffles otherwise).
    static func pinnedFirst(_ items: [ShelfItem]) -> [ShelfItem] {
        items.filter(\.isPinned) + items.filter { !$0.isPinned }
    }

    // MARK: Adding

    public enum AddResult: Equatable, Sendable {
        /// Everything that fit was added (or moved to the front).
        case done(added: Int)
        /// Some of the content is already on the shelf and the policy is `.ask`: nothing changed.
        case duplicates(count: Int)
        /// The shelf filled up: `pending` didn't fit and is waiting for room.
        case overflow(added: Int, pending: [ShelfInput])
    }

    /// Adds content in the order given, newest first, following the duplicate policy and the 20-item cap.
    @discardableResult
    public func add(_ inputs: [ShelfInput], duplicates policy: ShelfSettings.DuplicatePolicy) -> AddResult {
        var seen = Set<String>()
        let batch = inputs.filter { seen.insert($0.key).inserted }
        var existing: [String: UUID] = [:]
        for item in items where existing[item.key] == nil { existing[item.key] = item.id }

        let duplicates = batch.filter { existing[$0.key] != nil }
        var fresh = batch
        switch policy {
        case .ask where !duplicates.isEmpty:
            return .duplicates(count: duplicates.count)
        case .ask, .moveToFront:
            fresh = batch.filter { existing[$0.key] == nil }
            let ids = duplicates.compactMap { existing[$0.key] }
            let moved = ids.compactMap { id in items.first { $0.id == id } }
            items.removeAll { ids.contains($0.id) }
            items.insert(contentsOf: moved, at: 0)
        case .addAgain:
            break
        }

        let room = max(0, Self.capacity - items.count)
        let added = fresh.prefix(room).compactMap(makeItem)
        let pending = Array(fresh.dropFirst(room))
        items.insert(contentsOf: added, at: 0)
        save()
        return pending.isEmpty ? .done(added: added.count) : .overflow(added: added.count, pending: pending)
    }

    private func makeItem(_ input: ShelfInput) -> ShelfItem? {
        switch input {
        case .text(let text):
            return ShelfItem(kind: .text(text), addedAt: now())
        case .link(let url):
            return ShelfItem(kind: .link(url), addedAt: now())
        case .file(let url, let owned):
            do {
                let bookmark = try url.bookmarkData()
                return ShelfItem(kind: .file(bookmark: bookmark, owned: owned), path: url.resolvingSymlinksInPath().path, addedAt: now())
            } catch {
                logger.error("Couldn't keep \(url.lastPathComponent, privacy: .private): \(error.localizedDescription, privacy: .private)")
                if owned { deleteOwnedFile(at: url) }
                return nil
            }
        }
    }

    // MARK: Removing

    /// `keepingFiles`: owned files stay until the launch sweep (`removeOrphanedFiles`).
    public func remove(_ ids: some Collection<UUID>, keepingFiles: Bool = false) {
        let ids = Set(ids)
        guard !ids.isEmpty else { return }
        for item in items where ids.contains(item.id) && item.isOwnedFile && !keepingFiles {
            if let url = item.fileURL { deleteOwnedFile(at: url) }
        }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    /// Removes every item, or with `keepingPinned` every item that isn't pinned.
    public func clear(keepingPinned: Bool = false) {
        remove(items.filter { !keepingPinned || !$0.isPinned }.map(\.id))
    }

    // MARK: Pinning

    /// Pins or unpins items. Pinned items move to the front of the Shelf; unpinned ones go back to the
    /// front of the rest.
    public func setPinned(_ ids: some Collection<UUID>, _ pinned: Bool) {
        let ids = Set(ids)
        var changed = false
        for index in items.indices where ids.contains(items[index].id) && items[index].isPinned != pinned {
            items[index].isPinned = pinned
            // An unpinned item gets a fresh auto-clear window instead of expiring on the next open.
            if !pinned { items[index].addedAt = now() }
            changed = true
        }
        if changed { save() }
    }

    /// Puts pins and order back the way they were (Undo after pinning). Items added or removed since
    /// are left alone: new ones keep their place, removed ones stay removed.
    public func restorePins(_ pins: [UUID: Bool], order: [UUID]) {
        var rank: [UUID: Int] = [:]
        for (index, id) in order.enumerated() { rank[id] = index }
        for index in items.indices {
            if let pinned = pins[items[index].id] { items[index].isPinned = pinned }
        }
        // Items in the old order go back to it; anything newer stays in front, as it was added.
        let known = items.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
        let newer = items.filter { rank[$0.id] == nil }
        items = newer + known
        save()
    }

    /// Content that will never be added (the "Shelf is full" card was closed): delete its owned files.
    public func discard(_ inputs: [ShelfInput]) {
        for case .file(let url, true) in inputs { deleteOwnedFile(at: url) }
    }

    /// Deletes an owned file's folder, but only while it's still inside our `Files` folder:
    /// after a "move" drag-out it belongs to the user.
    private func deleteOwnedFile(at url: URL) {
        let files = filesDirectory.resolvingSymlinksInPath().path + "/"
        let path = url.resolvingSymlinksInPath().path
        guard path.hasPrefix(files) else { return }
        let relative = path.dropFirst(files.count)
        guard let folder = relative.split(separator: "/").first else { return }
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: files + folder))
    }

    /// Deletes owned files no item points to (e.g. waiting files when the app quit with a card open).
    /// Only looks inside our own `Files` folder, so it's safe at launch. Does nothing while an
    /// unreadable index is kept aside: its items' files would look orphaned.
    public func removeOrphanedFiles() {
        guard !keepsOrphanedFiles else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        guard !names.contains(where: { $0.hasPrefix("items-unreadable-") }) else { return }
        let files = filesDirectory.resolvingSymlinksInPath().path + "/"
        let used = Set(items.compactMap { item -> String? in
            guard item.isOwnedFile, let path = item.path else { return nil }
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard resolved.hasPrefix(files) else { return nil }
            return resolved.dropFirst(files.count).split(separator: "/").first.map(String.init)
        })
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: files)) ?? []
        for folder in folders where !used.contains(folder) {
            try? FileManager.default.removeItem(atPath: files + folder)
        }
    }

    // MARK: Editing

    /// Replaces a text or link item's content (the editor). With `save: false` the change stays in memory
    /// while typing; `saveEdits()` writes it.
    public func update(_ id: UUID, kind: ShelfItem.Kind, save shouldSave: Bool = true) {
        guard let index = items.firstIndex(where: { $0.id == id }), !items[index].isFile,
              items[index].kind != kind else { return }
        items[index].kind = kind
        hasUnsavedEdits = !shouldSave
        if shouldSave { save() }
    }

    /// Writes edits kept in memory by `update(_:kind:save:)`.
    public func saveEdits() {
        guard hasUnsavedEdits else { return }
        hasUnsavedEdits = false
        save()
    }

    @ObservationIgnored private var hasUnsavedEdits = false

    // MARK: Checking

    /// Follows moved and renamed files, removes items whose file is gone, and clears items older than
    /// `maxAge` (auto-clear). Runs when the notch opens; bookmarks are resolved off the main thread.
    public func prune(maxAge: TimeInterval?) async {
        let inputs: [BookmarkInput] = items.compactMap { item in
            guard case .file(let bookmark, _) = item.kind else { return nil }
            return BookmarkInput(id: item.id, bookmark: bookmark)
        }
        let resolved: [(UUID, ShelfBookmark.Resolution)]
        if inputs.isEmpty {
            resolved = []
        } else {
            let task: Task<[(UUID, ShelfBookmark.Resolution)], Never>
            if let existing = inFlightResolve, existing.inputs == inputs {
                task = existing.task
            } else {
                let resolve = resolveBookmark
                let newTask = Task.detached(priority: .utility) {
                    inputs.map { ($0.id, resolve($0.bookmark)) }
                }
                inFlightResolve = InFlightResolve(inputs: inputs, task: newTask)
                task = newTask
            }
            resolved = await task.value
            if inFlightResolve?.task == task {
                inFlightResolve = nil
            }
        }

        // Checked after the await, so an item pinned (or unpinned) meanwhile isn't cleared by mistake.
        // Pinned items never expire.
        let cutoff = maxAge.map { now().addingTimeInterval(-$0) }
        let expired = items.filter { item in !item.isPinned && (cutoff.map { item.addedAt < $0 } ?? false) }.map(\.id)
        var missing: [UUID] = []
        var changed = false
        for (id, resolution) in resolved {
            guard let index = items.firstIndex(where: { $0.id == id }) else { continue }
            switch resolution {
            case .missing:
                missing.append(id)
            case .unavailable:
                break // On a drive that isn't plugged in: keep it.
            case .found(let path, let refreshed):
                if items[index].path != path {
                    items[index].path = path
                    changed = true
                }
                if let refreshed, case .file(let current, let owned) = items[index].kind, current != refreshed {
                    items[index].kind = .file(bookmark: refreshed, owned: owned)
                    changed = true
                }
            }
        }
        let gone = Set(missing).union(expired)
        if !gone.isEmpty {
            // Missing files have nothing left to delete; expired owned files do.
            remove(gone)
        } else if changed {
            save()
        }
    }

    /// Time left until auto-clear removes `item`, or nil when pinned or auto-clear is off.
    public func expiry(for item: ShelfItem, maxAge: TimeInterval?) -> ShelfExpiry? {
        Self.expiry(for: item, maxAge: maxAge, now: now())
    }

    /// When `item`'s badge next changes: badges only move on whole hours before the deadline. Nil when it has none.
    public func nextExpiryChange(for item: ShelfItem, maxAge: TimeInterval?) -> Date? {
        Self.nextExpiryChange(for: item, maxAge: maxAge, now: now())
    }

    public static func nextExpiryChange(for item: ShelfItem, maxAge: TimeInterval?, now: Date) -> Date? {
        guard !item.isPinned, let maxAge, maxAge > 0 else { return nil }
        let deadline = item.addedAt.addingTimeInterval(maxAge)
        let remaining = deadline.timeIntervalSince(now)
        guard remaining > 0 else { return nil }
        return deadline.addingTimeInterval(-((remaining / 3_600).rounded(.up) - 1) * 3_600)
    }

    /// Time left until auto-clear removes `item` at `now`, or nil when pinned or auto-clear is off.
    public static func expiry(for item: ShelfItem, maxAge: TimeInterval?, now: Date) -> ShelfExpiry? {
        guard !item.isPinned, let maxAge, maxAge > 0 else { return nil }
        let remaining = item.addedAt.addingTimeInterval(maxAge).timeIntervalSince(now)
        if remaining < 3_600 { return .soon }
        if remaining < 86_400 { return .hours(Int(remaining / 3_600)) }
        let days = Int((remaining / 86_400).rounded(.up))
        return days > 30 ? .overThirtyDays : .days(days)
    }

    /// The item's file right now, following a move if needed.
    public func resolvedURL(for item: ShelfItem) -> URL? {
        guard case .file(let bookmark, _) = item.kind else { return nil }
        if case .found(let path, _) = ShelfBookmark.resolve(bookmark) { return URL(fileURLWithPath: path) }
        return nil
    }

    // MARK: Saving

    private func preserveUnreadableIndex() throws {
        let aside = directory.appending(path: "items-unreadable-\(Int(now().timeIntervalSince1970))-\(UUID().uuidString).json")
        try FileManager.default.moveItem(at: indexURL, to: aside)
        keepsOrphanedFiles = false
    }

    private func save() {
        hasUnsavedEdits = false
        // Whatever changed (a drop, a duplicate moved to the front, a pin), pinned items stay in front.
        let ordered = Self.pinnedFirst(items)
        if ordered.map(\.id) != items.map(\.id) { items = ordered }
        do {
            // If recovery failed at launch, retry before writing: never overwrite the only copy of
            // an unreadable index. Unique backup names also preserve repeated recoveries in one second.
            if keepsOrphanedFiles { try preserveUnreadableIndex() }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: indexURL, options: .atomic)
        } catch {
            logger.error("Couldn't save the Shelf: \(error.localizedDescription, privacy: .private)")
        }
        onChange?()
        for observer in observers.values { observer() }
    }

    /// Tells `action` about every change until `stopObserving(by:)` with the same `owner`.
    func observe(by owner: AnyObject, _ action: @escaping () -> Void) {
        observers[ObjectIdentifier(owner)] = action
    }

    func stopObserving(by owner: AnyObject) {
        observers[ObjectIdentifier(owner)] = nil
    }

    /// A new, empty folder inside `Files` for one owned item.
    public func newFilesFolder() throws -> URL {
        let folder = filesDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

/// How long an unpinned Shelf item has left before auto-clear removes it.
public enum ShelfExpiry: Equatable, Sendable {
    case overThirtyDays
    case days(Int)
    case hours(Int)
    case soon

    /// Short corner pill text ("2d", "12h", "soon", "30d+").
    public var badgeText: String {
        switch self {
        case .overThirtyDays:
            String(localized: "30d+", comment: "Short Shelf tile badge: more than 30 days until auto-clear")
        case .days(let days):
            String(localized: "\(days)d", comment: "Short Shelf tile badge: days until auto-clear")
        case .hours(let hours):
            String(localized: "\(hours)h", comment: "Short Shelf tile badge: hours until auto-clear")
        case .soon:
            String(localized: "soon", comment: "Short Shelf tile badge: clears within an hour")
        }
    }

    /// Plain-English spoken form for VoiceOver.
    public var accessibilityText: String {
        switch self {
        case .overThirtyDays:
            String(localized: "clears in over 30 days", comment: "VoiceOver; Shelf tile auto-clear time")
        case .days(1):
            String(localized: "clears in 1 day", comment: "VoiceOver; Shelf tile auto-clear time")
        case .days(let days):
            String(localized: "clears in \(days) days", comment: "VoiceOver; Shelf tile auto-clear time")
        case .hours(1):
            String(localized: "clears in 1 hour", comment: "VoiceOver; Shelf tile auto-clear time")
        case .hours(let hours):
            String(localized: "clears in \(hours) hours", comment: "VoiceOver; Shelf tile auto-clear time")
        case .soon:
            String(localized: "clears soon", comment: "VoiceOver; Shelf tile auto-clear time")
        }
    }
}

/// Resolving bookmarks without touching the main actor.
enum ShelfBookmark {
    enum Resolution: Sendable, Equatable {
        case found(path: String, refreshed: Data?)
        /// The file's drive isn't mounted.
        case unavailable
        case missing
    }

    static func resolve(_ bookmark: Data) -> Resolution {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark,
            options: [.withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            let volume = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: bookmark)?.volume
            if let volume, !FileManager.default.fileExists(atPath: volume.path) { return .unavailable }
            return .missing
        }
        let path = url.path
        // A trashed file still resolves; treat it as deleted.
        guard FileManager.default.fileExists(atPath: path), !path.contains("/.Trash/") else { return .missing }
        return .found(path: path, refreshed: isStale ? try? url.bookmarkData() : nil)
    }
}
