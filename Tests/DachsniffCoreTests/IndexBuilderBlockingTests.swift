import Testing
import Foundation
@testable import DachsniffCore

/// 멈추는 폴더 흉내: 지정한 경로의 읽기는 `release()` 전까지 돌아오지 않는다
/// (실제로는 macOS 개인정보 보호 동의를 기다리는 `open()`이 이렇게 멈춘다).
final class BlockingLister: @unchecked Sendable {
    let blockedPath: String
    private let shouldBlock: (String) -> Bool
    private let gate = DispatchSemaphore(value: 0)
    private let entered = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var released = false
    private var waiting = 0

    init(blocking path: String) {
        blockedPath = path
        shouldBlock = { $0 == path }
    }

    /// 조건에 맞는 모든 경로를 멈춘다(동의 하나에 묶인 형제 폴더들).
    init(blockingWhere predicate: @escaping (String) -> Bool) {
        blockedPath = ""
        shouldBlock = predicate
    }

    /// 지금 멈춰 있는 읽기 수.
    var waitingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return waiting
    }

    func list(_ path: String) -> Result<DirectoryListing, DirectoryScanner.Failure> {
        if shouldBlock(path) {
            lock.lock()
            let mustWait = !released
            if mustWait { waiting += 1 }
            lock.unlock()
            if mustWait {
                entered.signal()
                gate.wait()
            }
        }
        return DirectoryScanner.list(path)
    }

    /// 멈춘 읽기에 들어갈 때까지 기다린다.
    func waitUntilEntered(timeout: TimeInterval = 15) -> Bool {
        entered.wait(timeout: .now() + timeout) == .success
    }

    /// 지금 멈춰 있는 읽기를 모두 풀고, 이후로는 멈추지 않는다(동의를 받은 상태).
    func release() {
        lock.lock()
        released = true
        let count = waiting
        waiting = 0
        lock.unlock()
        for _ in 0..<count { gate.signal() }
    }
}

/// 다른 스레드에서 받은 값을 모은다.
final class LateRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [IndexBuilder.LateDirectory] = []

    func record(_ late: IndexBuilder.LateDirectory) {
        lock.lock()
        items.append(late)
        lock.unlock()
    }

    var all: [IndexBuilder.LateDirectory] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

@Suite final class IndexBuilderBlockingTests {
    private let tree: TemporaryTree
    private let lister: BlockingLister

    init() throws {
        tree = try TemporaryTree("blocking")
        try tree.makeFile("docs/a.txt")
        try tree.makeFile("protected/inner/secret.txt")
        try tree.makeFile("protected/top.txt")
        lister = BlockingLister(blocking: tree.fullPath("protected"))
    }

    deinit {
        lister.release()
    }

    private func makeBuilder(_ index: FileIndex) -> IndexBuilder {
        let builder = IndexBuilder(index: index, exclusions: .none, threadCount: 3)
        builder.lister = lister.list
        builder.blockedOpenTimeout = 0.2
        return builder
    }

    @Test func buildFinishesWithoutWaitingForABlockedDirectoryAndFillsItLater() async throws {
        let index = FileIndex()
        let builder = makeBuilder(index)
        let late = LateRecorder()
        builder.onLateDirectory = { late.record($0) }

        let report = builder.build(roots: [tree.path])

        #expect(report.blockedPaths == [tree.fullPath("protected")])
        #expect(report.progress.blocked == 1)
        #expect(!report.cancelled)
        #expect(index.lookup(path: tree.fullPath("docs/a.txt")) != nil)
        #expect(index.lookup(path: tree.fullPath("protected")) != nil)
        #expect(index.lookup(path: tree.fullPath("protected/top.txt")) == nil)
        #expect(builder.blockedDirectories.covering(tree.fullPath("protected/inner")) == [tree.fullPath("protected")])

        lister.release()

        #expect(await eventually { late.all.count == 1 })
        #expect(late.all.first == IndexBuilder.LateDirectory(path: tree.fullPath("protected"), entries: 3, denied: false))
        #expect(index.lookup(path: tree.fullPath("protected/inner/secret.txt")) != nil)
        #expect(builder.blockedDirectories.isEmpty)
    }

    @Test func lateResultsMergeWithEntriesAddedMeanwhile() async throws {
        let index = FileIndex()
        let builder = makeBuilder(index)
        let late = LateRecorder()
        builder.onLateDirectory = { late.record($0) }
        builder.build(roots: [tree.path])
        // 그 사이 갱신기가 같은 이름을 먼저 넣은 상황.
        let protected = try #require(index.lookup(path: tree.fullPath("protected")))
        index.insert(name: "top.txt", under: protected, isDirectory: false)

        lister.release()

        #expect(await eventually { late.all.count == 1 })
        let names = index.children(of: protected).compactMap { index.entry($0)?.name }.sorted()
        #expect(names == ["inner", "top.txt"])
    }

    @Test func cancelReturnsAtOnceEvenWhileADirectoryIsBlocked() throws {
        let index = FileIndex()
        let builder = makeBuilder(index)
        builder.blockedOpenTimeout = 60
        let finished = DispatchSemaphore(value: 0)
        let reportBox = LockedValue<IndexBuilder.Report?>(nil)
        let builderBox = LockedValue(builder)
        let root = tree.path
        Thread.detachNewThread {
            reportBox.set(builderBox.get().build(roots: [root]))
            finished.signal()
        }
        #expect(lister.waitUntilEntered())

        let started = Date()
        builder.cancel()
        let returned = finished.wait(timeout: .now() + 5) == .success

        #expect(returned)
        #expect(Date().timeIntervalSince(started) < 0.5)
        #expect(reportBox.get()?.cancelled == true)
    }

    @Test func updaterLeavesBlockedDirectoriesAlone() throws {
        let index = FileIndex()
        let builder = makeBuilder(index)
        builder.build(roots: [tree.path])
        let updater = IndexUpdater(
            index: index, exclusions: .none, crossesVolumes: false, lastEventID: 0,
            blocked: builder.blockedDirectories, onLateDirectory: nil
        )
        updater.builder.lister = lister.list

        let path = tree.fullPath("protected/new.txt")
        try tree.makeFile("protected/new.txt")
        updater.apply([FileEvent(path: path, flags: [.created, .isFile], id: 1)])
        updater.apply([FileEvent(path: tree.fullPath("protected"), flags: .mustScanSubDirs, id: 2)])

        #expect(index.lookup(path: path) == nil)
        builder.blockedDirectories.remove(tree.fullPath("protected"))
        lister.release()
        updater.apply([FileEvent(path: path, flags: [.created, .isFile], id: 3)])
        #expect(index.lookup(path: path) != nil)
    }

    @Test func updaterDoesNotWedgeOnAFolderThatBlocksAndRescansItLater() async throws {
        // 색인 때는 열렸지만(동의를 받아 둔 상태) 갱신 때 처음 멈추는 경우.
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])
        let updater = IndexUpdater(index: index, exclusions: .none)
        updater.builder.lister = lister.list
        updater.disk.timeout = 0.2
        let unblocked = LockedValue<[String]>([])
        updater.onUnblocked = { path in unblocked.set(unblocked.get() + [path]) }
        try tree.makeFile("protected/added-later.txt")

        let started = Date()
        updater.apply([FileEvent(path: tree.fullPath("protected"), flags: .mustScanSubDirs, id: 1)])

        #expect(Date().timeIntervalSince(started) < 2)
        #expect(updater.blockedDirectories.covering(tree.fullPath("protected/x")) == [tree.fullPath("protected")])
        #expect(index.lookup(path: tree.fullPath("protected/top.txt")) != nil)
        lister.release()
        #expect(await eventually { unblocked.get() == [self.tree.fullPath("protected")] })
        #expect(updater.blockedDirectories.isEmpty)
        var outcome = IndexUpdater.Outcome()
        updater.rescan(tree.fullPath("protected"), outcome: &outcome)
        #expect(index.lookup(path: tree.fullPath("protected/added-later.txt")) != nil)
    }

    @Test func siblingsBlockedByTheSameConsentAreDeferredNotEachGivenAThread() async throws {
        let containers = tree.fullPath("Containers")
        for number in 0..<12 { try tree.makeFile("Containers/app\(number)/Data/file\(number).txt") }
        let siblings = BlockingLister(blockingWhere: { $0.hasPrefix(containers + "/") && $0.hasSuffix("/Data") })
        let index = FileIndex()
        let builder = IndexBuilder(index: index, exclusions: .none, threadCount: 3)
        builder.lister = siblings.list
        builder.blockedOpenTimeout = 0.2
        let late = LateRecorder()
        builder.onLateDirectory = { late.record($0) }

        let started = Date()
        let report = builder.build(roots: [tree.path])

        #expect(Date().timeIntervalSince(started) < 5)
        #expect(report.progress.blocked == 12)
        // 문턱(4)을 넘긴 뒤의 형제는 열지 않고 미뤘다. 멈춘 스레드는 문턱 언저리에서 그친다.
        #expect(siblings.waitingCount <= BlockedSiblingGate.threshold + 3)
        #expect(index.lookup(path: tree.fullPath("docs/a.txt")) != nil)

        siblings.release()

        #expect(await eventually { late.all.count == 12 })
        #expect((0..<12).allSatisfy { index.lookup(path: self.tree.fullPath("Containers/app\($0)/Data/file\($0).txt")) != nil })
        #expect(builder.blockedDirectories.isEmpty)
    }

    @Test func insertMergingKeepsExistingIDsAndReplacesKindChanges() throws {
        let index = makeIndex(["dir/same.txt", "dir/was-file"])
        let dir = try #require(index.lookup(path: "/r/dir"))
        let same = try #require(index.lookup(path: "/r/dir/same.txt"))
        var listing = DirectoryListing()
        listing.append(name: "same.txt", kind: [], size: 5)
        listing.append(name: "was-file", kind: .directory)
        listing.append(name: "new.txt", kind: [])

        let ids = index.write { $0.insertMerging(listing, parent: dir) }

        #expect(ids[0] == same)
        #expect(index.entry(same)?.size == 5)
        #expect(index.entry(ids[1])?.isDirectory == true)
        #expect(index.children(of: dir).count == 3)
    }
}

/// 스레드 사이에 값 하나를 넘긴다.
final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func set(_ newValue: Value) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
