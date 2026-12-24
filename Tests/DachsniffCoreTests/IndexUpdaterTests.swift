import Testing
import Foundation
@testable import DachsniffCore

@Suite final class IndexUpdaterTests {
    private let tree: TemporaryTree
    private let index = FileIndex()
    private let updater: IndexUpdater
    private var nextID: UInt64 = 100

    init() throws {
        tree = try TemporaryTree("updater")
        try tree.makeFile("a/one.txt", bytes: 1)
        try tree.makeFile("a/deep/two.txt", bytes: 2)
        try tree.makeFile("b/three.txt", bytes: 3)
        let exclusions = IndexExclusions(directoryNames: ["excluded"])
        IndexBuilder(index: index, exclusions: exclusions).build(roots: [tree.path])
        updater = IndexUpdater(index: index, exclusions: exclusions, lastEventID: 99)
    }

    private func event(_ relative: String, _ flags: FileEventFlags, inode: UInt64? = nil) -> FileEvent {
        nextID += 1
        let path = relative.isEmpty ? tree.path : tree.fullPath(relative)
        return FileEvent(path: path, flags: flags, id: nextID, inode: inode)
    }

    private func inode(_ relative: String) -> UInt64 {
        var info = stat()
        lstat(tree.fullPath(relative), &info)
        return UInt64(info.st_ino)
    }

    private func has(_ relative: String) -> Bool {
        index.lookup(path: tree.fullPath(relative)) != nil
    }

    @Test func appliesCreateModifyAndRemove() throws {
        try tree.makeFile("a/new.txt", bytes: 7)
        updater.apply([event("a/new.txt", [.created, .isFile])])
        #expect(has("a/new.txt"))

        try tree.makeFile("a/new.txt", bytes: 70)
        updater.apply([event("a/new.txt", [.modified, .isFile])])
        #expect(index.entry(index.lookup(path: tree.fullPath("a/new.txt"))!)?.size == 70)

        try tree.remove("a/new.txt")
        updater.apply([event("a/new.txt", [.removed, .isFile])])
        #expect(!has("a/new.txt"))
        #expect(updater.lastEventID == nextID)
    }

    @Test func ignoresChangesInsideExcludedPaths() throws {
        let updater = IndexUpdater(index: index, exclusions: IndexExclusions(paths: [tree.fullPath("a/deep")]), lastEventID: 99)
        try tree.makeFile("a/deep/new.txt", bytes: 1)
        let outcome = updater.apply([event("a/deep/new.txt", [.created, .isFile])])

        #expect(!has("a/deep/new.txt"))
        #expect(outcome.appliedPaths == 0)
        #expect(updater.lastEventID == nextID)
    }

    @Test func coalescedCreateAndRemoveFollowsTheDisk() throws {
        updater.apply([event("ghost.txt", [.created, .removed, .isFile])])

        #expect(!has("ghost.txt"))
    }

    @Test func renamePairedByInodeMovesTheEntry() throws {
        let before = try #require(index.lookup(path: tree.fullPath("a/one.txt")))
        try tree.move("a/one.txt", "b/uno.txt")
        let node = inode("b/uno.txt")

        updater.apply([event("a/one.txt", [.renamed, .isFile], inode: node), event("b/uno.txt", [.renamed, .isFile], inode: node)])

        #expect(index.lookup(path: tree.fullPath("b/uno.txt")) == before)
        #expect(!has("a/one.txt"))
    }

    @Test func directoryRenameCarriesItsSubtree() throws {
        let deep = try #require(index.lookup(path: tree.fullPath("a/deep/two.txt")))
        try tree.move("a", "renamed")
        let node = inode("renamed")

        updater.apply([event("a", [.renamed, .isDirectory], inode: node), event("renamed", [.renamed, .isDirectory], inode: node)])

        #expect(index.lookup(path: tree.fullPath("renamed/deep/two.txt")) == deep)
        #expect(!has("a"))
    }

    @Test func unpairedRenameRemovesAndRescansTheNewPlace() throws {
        try tree.move("a", "elsewhere")

        updater.apply([event("a", [.renamed, .isDirectory]), event("elsewhere", [.renamed, .isDirectory])])

        #expect(has("elsewhere/deep/two.txt"))
        #expect(!has("a"))
    }

    @Test func newDirectoryIsIndexedWithItsContents() throws {
        try tree.makeFile("c/x/y/z.txt")

        updater.apply([event("c", [.created, .isDirectory])])

        #expect(has("c/x/y/z.txt"))
    }

    @Test func unchangedEventsKeepIndexCleanAndAdvanceCursor() {
        let before = index.changeCount
        let scan = updater.apply([event("a", .mustScanSubDirs)])
        #expect(scan.rescannedDirectories == 2)
        updater.apply([event("a/one.txt", .modified), event("a/ghost.txt", .removed)])
        #expect(index.changeCount == before)
        #expect(updater.lastEventID == nextID)
    }

    @Test func rescanUpdatesNestedSizeEvenWhenAllNamesMatch() throws {
        let sizes = index.folderSizes()
        let original = try #require(sizes.size(ofFolderAt: tree.fullPath("a")))
        let before = index.changeCount
        try tree.makeFile("a/deep/two.txt", bytes: 131_072)
        updater.apply([event("a", .mustScanSubDirs)])
        let updated = try #require(sizes.size(ofFolderAt: tree.fullPath("a")))
        #expect(updated > original)
        #expect(index.changeCount > before)
        let after = index.changeCount
        updater.apply([event("a", .mustScanSubDirs)])
        #expect(index.changeCount == after)
    }

    @Test func mustScanSubDirsReconcilesTheSubtree() throws {
        try tree.remove("a/deep/two.txt")
        try tree.makeFile("a/deep/fresh.txt")
        try tree.makeFile("a/deep/newdir/inner.txt")
        try tree.makeFile("a/one.txt", bytes: 11)

        let outcome = updater.apply([event("a", [.mustScanSubDirs])])

        #expect(!has("a/deep/two.txt"))
        #expect(has("a/deep/fresh.txt"))
        #expect(has("a/deep/newdir/inner.txt"))
        #expect(index.entry(index.lookup(path: tree.fullPath("a/one.txt"))!)?.size == 11)
        #expect(outcome.rescannedDirectories >= 2)
    }

    /// 통째로 다시 색인하는 일은 엔진이 때를 정해 한다. 낱낱의 변경과 작은 범위는 바로 반영하도록 남긴다.
    @Test func largeRescansAreTakenOutOfTheBatch() {
        let change = event("a/one.txt", [.modified, .isFile]), small = event("a", .mustScanSubDirs)
        var events = [change, event("", [.mustScanSubDirs, .userDropped]), small]
        #expect(updater.takeLargeRescans(from: &events))
        #expect(events == [change, small])
        #expect(!updater.takeLargeRescans(from: &events))
        #expect(events == [change, small])

        updater.largeRescanEntryCount = 1
        #expect(updater.takeLargeRescans(from: &events))
        #expect(events == [change])
    }

    @Test func manyChangesInOneFolderRescanItOnce() throws {
        updater.directoryRescanThreshold = 4
        var events: [FileEvent] = []
        for number in 0..<10 {
            try tree.makeFile("b/bulk\(number).txt")
            events.append(event("b/bulk\(number).txt", [.created, .isFile]))
        }

        let outcome = updater.apply(events)

        #expect(outcome.rescannedDirectories == 1)
        #expect((0..<10).allSatisfy { has("b/bulk\($0).txt") })
        #expect(has("b/three.txt"))
    }

    /// 한 폴더의 많은 변경은 이벤트가 여러 묶음으로 나뉘어 온다.
    @Test func changesAlreadyInTheLastListingDoNotRescanTheFolder() throws {
        updater.directoryRescanThreshold = 4
        for number in 0..<8 { try tree.makeFile("b/bulk\(number).txt") }
        let events = (0..<8).map { event("b/bulk\($0).txt", [.created, .isFile]) }

        #expect(updater.apply(Array(events.prefix(4))).rescannedDirectories == 1)
        #expect(updater.apply(Array(events.suffix(4))).rescannedDirectories == 0)
        #expect((0..<8).allSatisfy { has("b/bulk\($0).txt") })

        // 목록을 읽은 뒤에 일어난 변경이면 다시 읽는다.
        nextID = FileEventStream.currentEventID
        for number in 8..<12 { try tree.makeFile("b/bulk\(number).txt") }
        let later = updater.apply((8..<12).map { event("b/bulk\($0).txt", [.created, .isFile]) })
        #expect(later.rescannedDirectories == 1)
        #expect((8..<12).allSatisfy { has("b/bulk\($0).txt") })
    }

    /// 항목이 많은 폴더에서 몇 개만 바뀌면 폴더 전체를 다시 읽지 않는다.
    @Test func aFewChangesInALargeFolderDoNotRescanIt() throws {
        updater.directoryRescanThreshold = 4
        updater.largeDirectoryRescanThreshold = 12
        let folder = try #require(index.lookup(path: tree.fullPath("b")))
        // 디스크에 없는 항목으로 채운다. 폴더를 다시 읽으면 사라진다.
        for number in 0..<500 { index.insert(name: "ghost\(number)", under: folder, isDirectory: false) }
        func change(_ numbers: Range<Int>) throws -> [FileEvent] {
            nextID = FileEventStream.currentEventID
            for number in numbers { try tree.makeFile("b/bulk\(number).txt") }
            return numbers.map { event("b/bulk\($0).txt", [.created, .isFile]) }
        }

        #expect(updater.apply(try change(0..<9)).rescannedDirectories == 0)
        #expect((0..<9).allSatisfy { has("b/bulk\($0).txt") })
        #expect(has("b/ghost0"))

        // 크기와 상관없이 다시 읽는 수를 넘었다.
        #expect(updater.apply(try change(9..<21)).rescannedDirectories == 1)
        #expect((0..<21).allSatisfy { has("b/bulk\($0).txt") })
        #expect(!has("b/ghost0"))
    }

    @Test func ignoresExcludedDirectories() throws {
        try tree.makeFile("a/excluded/file.txt")

        updater.apply([event("a/excluded", [.created, .isDirectory]), event("a/excluded/file.txt", [.created, .isFile])])

        #expect(!has("a/excluded"))
        #expect(!has("a/excluded/file.txt"))
    }

    @Test func reportsStreamStateFlags() throws {
        let done = updater.apply([FileEvent(path: "", flags: .historyDone, id: 500)])
        #expect(done.historyDone)
        #expect(updater.lastEventID == 500)

        let wrapped = updater.apply([FileEvent(path: tree.fullPath("a"), flags: [.eventIdsWrapped], id: 3)])
        #expect(updater.lastEventID == 3)
        #expect(!wrapped.needsRebuild)

        let root = updater.apply([event("", .rootChanged)])
        #expect(root.needsRebuild)

        let unmount = updater.apply([FileEvent(path: "/Volumes/Other", flags: .unmount, id: 600)])
        #expect(unmount.volumesChanged)
        #expect(!unmount.needsRebuild)
    }

    @Test func removingTheRootAsksForRebuild() throws {
        let outcome = updater.apply([FileEvent(path: tree.path + "-missing", flags: .removed, id: 7)])
        #expect(!outcome.needsRebuild)

        try FileManager.default.removeItem(atPath: tree.path)
        #expect(updater.apply([event("", [.removed, .isDirectory])]).needsRebuild)
    }

    // MARK: - 실제 FSEvents

    @Test func followsARealEventStream() async throws {
        let queue = DispatchQueue(label: "test.updater.events")
        let options = FileEventStream.Options(latency: 0.05, sinceEventID: FileEventStream.currentEventID)
        let stream = FileEventStream(paths: [tree.path], options: options, queue: queue) { [updater] events in
            updater.apply(events)
        }
        #expect(stream.start())
        defer { stream.stop() }

        try tree.makeFile("live/created.txt")
        try tree.move("b/three.txt", "b/drei.txt")
        try tree.remove("a/deep")

        let applied = await eventually {
            queue.sync {
                self.has("live/created.txt") && self.has("b/drei.txt") && !self.has("b/three.txt") && !self.has("a/deep")
            }
        }
        #expect(applied)
    }
}
