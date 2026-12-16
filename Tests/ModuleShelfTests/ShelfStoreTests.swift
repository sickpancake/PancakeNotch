import Foundation
import AppKit
import os
import Testing
@testable import ModuleShelf

/// A throwaway Shelf folder plus a few real files to shelve.
@MainActor
final class ShelfFixture {
    let root: URL
    var clock = Date(timeIntervalSince1970: 1_000_000)

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "ShelfTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root.appending(path: "Docs"), withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var shelfDirectory: URL { root.appending(path: "Shelf", directoryHint: .isDirectory) }

    func makeStore() -> ShelfStore {
        let time = clock
        return ShelfStore(directory: shelfDirectory, now: { time })
    }

    func file(_ name: String) throws -> URL {
        let url = root.appending(path: "Docs/\(name)")
        try Data(name.utf8).write(to: url)
        return url
    }

    func files(_ count: Int) throws -> [ShelfInput] {
        try (0..<count).map { .file(try file("f\($0).txt"), owned: false) }
    }
}

@MainActor
struct ShelfStoreTests {
    @Test func addsNewestFirstAndPersists() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        store.add([.text("first")], duplicates: .ask)
        store.add([.link(URL(string: "https://example.com")!), .file(try fixture.file("a.pdf"), owned: false)], duplicates: .ask)
        #expect(store.items.map(\.displayName) == ["example.com", "a.pdf", "first"])

        let reloaded = fixture.makeStore()
        #expect(reloaded.items == store.items)
    }

    @Test func askingAboutDuplicatesChangesNothing() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let file = try fixture.file("a.pdf")
        store.add([.file(file, owned: false), .text("x")], duplicates: .ask)
        let before = store.items
        #expect(store.add([.file(file, owned: false), .text("new")], duplicates: .ask) == .duplicates(count: 1))
        #expect(store.items == before)
    }

    @Test func moveToFrontReordersWithoutCopies() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        store.add([.text("old")], duplicates: .ask)
        store.add([.text("newer")], duplicates: .ask)
        store.add([.text("old"), .text("brand new")], duplicates: .moveToFront)
        #expect(store.items.map(\.displayName) == ["brand new", "old", "newer"])
    }

    @Test func addAgainKeepsBoth() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        store.add([.text("same")], duplicates: .ask)
        store.add([.text("same")], duplicates: .addAgain)
        #expect(store.items.count == 2)
    }

    @Test func duplicatesWithinOneDropCollapse() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        store.add([.text("a"), .text("a")], duplicates: .ask)
        #expect(store.items.count == 1)
    }

    @Test func fillsToCapacityAndHoldsTheRest() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let inputs = try fixture.files(22)
        let result = store.add(inputs, duplicates: .ask)
        #expect(result == .overflow(added: 20, pending: Array(inputs.suffix(2))))
        #expect(store.isFull)

        store.remove(store.items.prefix(1).map(\.id))
        #expect(store.add(Array(inputs.suffix(2)), duplicates: .ask) == .overflow(added: 1, pending: [inputs[21]]))
    }

    @Test func removingOwnedItemsDeletesTheirFilesOnly() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let ownedFolder = try store.newFilesFolder()
        let owned = ownedFolder.appending(path: "Image.png")
        try Data([1, 2, 3]).write(to: owned)
        let userFile = try fixture.file("mine.txt")
        store.add([.file(owned, owned: true), .file(userFile, owned: false)], duplicates: .ask)

        store.clear()
        #expect(store.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: ownedFolder.path))
        #expect(FileManager.default.fileExists(atPath: userFile.path))
    }

    @Test func removingAfterDragOutKeepsTheFileUntilTheNextLaunch() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let ownedFolder = try store.newFilesFolder()
        try Data([1]).write(to: ownedFolder.appending(path: "Photo.png"))
        store.add([.file(ownedFolder.appending(path: "Photo.png"), owned: true)], duplicates: .ask)

        // The app it was dragged to may still be copying it.
        store.remove(store.items.map(\.id), keepingFiles: true)
        #expect(store.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: ownedFolder.path))
        fixture.makeStore().removeOrphanedFiles()
        #expect(!FileManager.default.fileExists(atPath: ownedFolder.path))
    }

    @Test func ownedFileMovedOutIsNotDeleted() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let owned = try store.newFilesFolder().appending(path: "Photo.png")
        try Data([1]).write(to: owned)
        store.add([.file(owned, owned: true)], duplicates: .ask)
        let movedTo = fixture.root.appending(path: "Docs/Photo.png")
        try FileManager.default.moveItem(at: owned, to: movedTo)

        store.clear()
        #expect(FileManager.default.fileExists(atPath: movedTo.path))
    }

    @Test func discardingHeldItemsDeletesTheirFiles() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let folder = try store.newFilesFolder()
        let owned = folder.appending(path: "Mail.pdf")
        try Data([1]).write(to: owned)
        store.discard([.file(owned, owned: true)])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func pruneFollowsRenamesAndDropsDeletedFiles() async throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let renamed = try fixture.file("before.txt")
        let deleted = try fixture.file("gone.txt")
        store.add([.file(renamed, owned: false), .file(deleted, owned: false), .text("note")], duplicates: .ask)

        let after = renamed.deletingLastPathComponent().appending(path: "after.txt")
        try FileManager.default.moveItem(at: renamed, to: after)
        try FileManager.default.removeItem(at: deleted)
        await store.prune(maxAge: nil)

        #expect(store.items.map(\.displayName) == ["after.txt", "note"])
    }

    @Test func homeFilePresentationReusesAnIconUntilTheFileOrScaleChanges() throws {
        let fixture = try ShelfFixture()
        let original = try fixture.file("before.txt")
        var item = ShelfItem(kind: .file(bookmark: Data(), owned: false), path: original.path, addedAt: fixture.clock)
        let presentation = ShelfWidgetFilePresentation()
        let first = try #require(presentation.file(for: item, scale: 2))
        #expect(presentation.file(for: item, scale: 2)?.icon === first.icon)
        #expect(first.name == item.displayName)
        let bitmap = try #require(first.icon.representations.first)
        #expect(bitmap.pixelsWide <= 52 && bitmap.pixelsHigh <= 52)

        let renamed = original.deletingLastPathComponent().appending(path: "after.txt")
        try FileManager.default.moveItem(at: original, to: renamed)
        item.path = renamed.path
        let moved = try #require(presentation.file(for: item, scale: 2))
        #expect(moved.name == item.displayName && moved.name != first.name)
        #expect(moved.icon !== first.icon)

        let replacement = try fixture.file("replacement.txt")
        try FileManager.default.removeItem(at: renamed)
        try FileManager.default.moveItem(at: replacement, to: renamed)
        let replaced = try #require(presentation.file(for: item, scale: 2))
        #expect(replaced.icon !== moved.icon)
        let scaled = try #require(presentation.file(for: item, scale: 1))
        #expect(scaled.icon !== replaced.icon)
        try FileManager.default.removeItem(at: renamed)
        #expect(presentation.file(for: item, scale: 1)?.icon !== scaled.icon)

        let note = ShelfItem(kind: .text("note"), addedAt: fixture.clock)
        let link = ShelfItem(kind: .link(try #require(URL(string: "https://example.com"))), addedAt: fixture.clock)
        #expect(presentation.file(for: note, scale: 1) == nil)
        #expect(presentation.file(for: link, scale: 1) == nil)
    }

    @Test func autoClearRemovesOldItems() async throws {
        let fixture = try ShelfFixture()
        let old = fixture.makeStore()
        old.add([.text("old")], duplicates: .ask)
        fixture.clock += 2 * 86_400
        let store = fixture.makeStore()
        store.add([.text("fresh")], duplicates: .ask)

        await store.prune(maxAge: 86_400)
        #expect(store.items.map(\.displayName) == ["fresh"])
    }

    @Test func expiryBadgeShowsTimeLeftForUnpinnedItemsOnly() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        store.add([.text("pinned"), .text("item")], duplicates: .ask)
        let pinnedID = try #require(store.items.first { $0.displayName == "pinned" }?.id)
        store.setPinned([pinnedID], true)

        let week = ShelfSettings.AutoClear.week.maxAge
        let item = try #require(store.items.first { $0.displayName == "item" })
        let pinned = try #require(store.items.first { $0.displayName == "pinned" })

        // Auto-clear off or pinned: no badge.
        #expect(store.expiry(for: item, maxAge: ShelfSettings.AutoClear.never.maxAge) == nil)
        #expect(store.expiry(for: pinned, maxAge: week) == nil)

        // Added 5 days ago with a 7-day cutoff → "2d".
        fixture.clock += 5 * 86_400
        let atFiveDays = fixture.makeStore()
        let twoDays = atFiveDays.expiry(for: item, maxAge: week)
        #expect(twoDays == .days(2))
        #expect(twoDays?.badgeText == "2d")
        #expect(twoDays?.accessibilityText == "clears in 2 days")

        // Under a day (12h left) → "12h".
        fixture.clock += 1.5 * 86_400
        let atTwelveHours = fixture.makeStore()
        let twelveHours = atTwelveHours.expiry(for: item, maxAge: week)
        #expect(twelveHours == .hours(12))
        #expect(twelveHours?.badgeText == "12h")
        #expect(twelveHours?.accessibilityText == "clears in 12 hours")

        // Within an hour (30 min left) and past cutoff → "soon".
        fixture.clock += 11.5 * 3_600
        #expect(fixture.makeStore().expiry(for: item, maxAge: week)?.badgeText == "soon")
        fixture.clock += 3_600
        #expect(fixture.makeStore().expiry(for: item, maxAge: week)?.badgeText == "soon")

        // Very long window caps at "30d+".
        let longWindow = ShelfStore.expiry(for: item, maxAge: 45 * 86_400, now: item.addedAt)
        #expect(longWindow == .overThirtyDays)
        #expect(longWindow?.badgeText == "30d+")

        // Newly unpinned item gets a fresh window.
        let unpinStore = fixture.makeStore()
        unpinStore.setPinned([pinnedID], false)
        let unpinned = try #require(unpinStore.items.first { $0.id == pinnedID })
        #expect(unpinStore.expiry(for: unpinned, maxAge: week) == .days(7))
        #expect(unpinStore.expiry(for: unpinned, maxAge: week)?.badgeText == "7d")
    }

    @Test func expiryBadgeNextChangesOnTheHourBeforeTheDeadline() {
        let item = ShelfItem(kind: .text("item"), addedAt: Date(timeIntervalSince1970: 0))
        let week = ShelfSettings.AutoClear.week.maxAge
        let deadline = Date(timeIntervalSince1970: 7 * 86_400)
        // 36h left: the next whole hour; day badges change on those hours too (2d → 1d → 23h).
        let atTwoDays = deadline.addingTimeInterval(-36 * 3_600)
        #expect(ShelfStore.nextExpiryChange(for: item, maxAge: week, now: atTwoDays) == deadline.addingTimeInterval(-35 * 3_600))
        #expect(ShelfStore.expiry(for: item, maxAge: week, now: deadline.addingTimeInterval(-86_400 - 1)) == .days(2))
        #expect(ShelfStore.expiry(for: item, maxAge: week, now: deadline.addingTimeInterval(-86_400)) == .days(1))
        #expect(ShelfStore.expiry(for: item, maxAge: week, now: deadline.addingTimeInterval(-86_400 + 1)) == .hours(23))
        // 1h (90 min left) becomes soon with an hour left; then the deadline; nothing after it, or when off.
        #expect(ShelfStore.nextExpiryChange(for: item, maxAge: week, now: deadline.addingTimeInterval(-5_400)) == deadline.addingTimeInterval(-3_600))
        #expect(ShelfStore.nextExpiryChange(for: item, maxAge: week, now: deadline.addingTimeInterval(-60)) == deadline)
        #expect(ShelfStore.nextExpiryChange(for: item, maxAge: week, now: deadline) == nil)
        #expect(ShelfStore.nextExpiryChange(for: item, maxAge: nil, now: atTwoDays) == nil)
    }

    /// The real notch's Shelf and the app window's live one both hear about every change.
    @Test func twoShelvesOnOneStoreBothHearChanges() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let first = NSObject(), second = NSObject()
        var heard: [String] = []
        store.observe(by: first) { heard.append("first") }
        store.observe(by: second) { heard.append("second") }
        store.add([.text("a")], duplicates: .ask)
        #expect(heard.sorted() == ["first", "second"])
        store.stopObserving(by: second)
        heard = []
        store.clear()
        #expect(heard == ["first"])
    }

    @Test func notifiesOnChange() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        var changes = 0
        store.onChange = { changes += 1 }
        store.add([.text("a")], duplicates: .ask)
        store.clear()
        #expect(changes == 2)
    }

    @Test func pruneSharesInFlightBatchAndRefreshesWhenItemsChange() async throws {
        let fixture = try ShelfFixture()
        let fileA = try fixture.file("a.txt")
        let fileB = try fixture.file("b.txt")
        let fileC = try fixture.file("c.txt")
        let release = DispatchSemaphore(value: 0)
        let state = OSAllocatedUnfairLock(initialState: (calls: 0, shouldBlock: true))
        let clock = OSAllocatedUnfairLock(initialState: fixture.clock)
        let store = ShelfStore(
            directory: fixture.shelfDirectory,
            now: { clock.withLock { $0 } },
            resolveBookmark: { data in
                let shouldBlock = state.withLock { s -> Bool in
                    s.calls += 1
                    if s.shouldBlock {
                        s.shouldBlock = false
                        return true
                    }
                    return false
                }
                if shouldBlock { release.wait() }
                let resolved = ShelfBookmark.resolve(data)
                if case .found(let path, _) = resolved, path == fileB.path {
                    return .unavailable
                }
                return resolved
            }
        )
        store.add([.file(fileA, owned: false), .file(fileB, owned: false)], duplicates: .ask)
        let idA = try #require(store.items.first { $0.path == fileA.path }?.id)
        clock.withLock { $0 += 2 * 86_400 }

        // Two rapid prunes over the same bookmarks share one resolution pass.
        let first = Task { await store.prune(maxAge: 86_400) }
        for _ in 0..<200 where state.withLock({ $0.calls }) < 1 {
            try await Task.sleep(for: .milliseconds(5))
        }
        let second = Task { await store.prune(maxAge: 86_400) }
        await Task.yield()
        // Pin fileA while the batch is in flight so it must survive expiry.
        store.setPinned([idA], true)
        release.signal()
        await first.value
        await second.value

        #expect(state.withLock { $0.calls } == 2)
        #expect(store.items.map(\.id) == [idA])

        // Adding a new file while a batch is in flight launches a fresh pass for the changed set.
        state.withLock { $0.shouldBlock = true }
        let third = Task { await store.prune(maxAge: nil) }
        for _ in 0..<200 where state.withLock({ $0.calls }) < 3 {
            try await Task.sleep(for: .milliseconds(5))
        }
        store.add([.file(fileC, owned: false)], duplicates: .ask)
        let fourth = Task { await store.prune(maxAge: nil) }
        release.signal()
        await third.value
        await fourth.value

        #expect(state.withLock { $0.calls } == 5)
        #expect(store.items.count == 2)
    }
}

@MainActor
struct ShelfOrphanTests {
    @Test func launchSweepKeepsOnlyFilesItemsPointTo() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let kept = try store.newFilesFolder()
        try Data([1]).write(to: kept.appending(path: "a.png"))
        store.add([.file(kept.appending(path: "a.png"), owned: true)], duplicates: .ask)
        let orphan = try store.newFilesFolder()
        try Data([1]).write(to: orphan.appending(path: "b.png"))

        store.removeOrphanedFiles()
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
    }
    @Test(arguments: [0o000, 0o500])
    func failedIndexRecoveryIsRetriedBeforeSaving(permissions: Int) throws {
        let fixture = try ShelfFixture()
        let directory = fixture.shelfDirectory
        let index = directory.appending(path: "items.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let unreadable = Data("unreadable index".utf8)
        try unreadable.write(to: index)
        // Neither looking up the index nor moving it aside may work until access is restored.
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        let reopened = fixture.makeStore()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        #expect(try Data(contentsOf: index) == unreadable)
        reopened.add([.text("new note")], duplicates: .ask)

        let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("items-unreadable-") }
        #expect(try backups.map { try Data(contentsOf: $0) }.contains(unreadable))
        #expect(fixture.makeStore().items.map(\.displayName) == ["new note"])
    }

    @Test func repeatedUnreadableIndexesAreEachPreserved() throws {
        let fixture = try ShelfFixture()
        let index = fixture.shelfDirectory.appending(path: "items.json")
        try FileManager.default.createDirectory(at: fixture.shelfDirectory, withIntermediateDirectories: true)
        let first = Data("first unreadable index".utf8)
        let second = Data("second unreadable index".utf8)
        try first.write(to: index)
        _ = fixture.makeStore()
        // The fixture's clock is unchanged: a second recovery in the same second mustn't collide.
        try second.write(to: index)
        let reopened = fixture.makeStore()
        reopened.add([.text("new note")], duplicates: .ask)

        let backups = try FileManager.default.contentsOfDirectory(at: fixture.shelfDirectory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("items-unreadable-") }
        let saved = try backups.map { try Data(contentsOf: $0) }
        #expect(saved.contains(first))
        #expect(saved.contains(second))
        #expect(fixture.makeStore().items.map(\.displayName) == ["new note"])
    }

    @Test func unreadableIndexKeepsItsFiles() throws {
        let fixture = try ShelfFixture()
        let store = fixture.makeStore()
        let owned = try store.newFilesFolder()
        try Data([1]).write(to: owned.appending(path: "a.png"))
        store.add([.file(owned.appending(path: "a.png"), owned: true)], duplicates: .ask)
        let index = fixture.shelfDirectory.appending(path: "items.json")
        try Data("not json".utf8).write(to: index)

        // Starts empty, keeps the unreadable list aside and doesn't sweep the files it points to,
        // in this launch or later ones.
        let reopened = fixture.makeStore()
        #expect(reopened.items.isEmpty)
        reopened.removeOrphanedFiles()
        reopened.add(try fixture.files(1), duplicates: .ask)
        fixture.makeStore().removeOrphanedFiles()
        #expect(FileManager.default.fileExists(atPath: owned.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.shelfDirectory.path)
        #expect(names.contains { $0.hasPrefix("items-unreadable-") })
    }
}
