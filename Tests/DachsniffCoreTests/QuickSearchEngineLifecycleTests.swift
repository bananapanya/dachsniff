import Testing
import Foundation
@testable import DachsniffCore

/// 실제 디스크에서 드러난 문제들: 멈추는 폴더, 멈추지 않는 `stop()`, 준비된 색인을 저장하지 않음, 반쯤 반영한 색인.
@Suite final class QuickSearchEngineLifecycleTests {
    private let tree: TemporaryTree
    private let snapshot: URL
    private let lister: BlockingLister

    init() throws {
        tree = try TemporaryTree("engine-life")
        snapshot = tree.url("state/index.fpix")
        try tree.makeFile("content/docs/plan.txt")
        try tree.makeFile("content/protected/secret-plan.txt")
        lister = BlockingLister(blocking: tree.fullPath("content/protected"))
    }

    deinit {
        lister.release()
    }

    private func makeEngine(blocking: Bool) -> QuickSearchEngine {
        let engine = QuickSearchEngine(configuration: .init(
            roots: [tree.fullPath("content")], exclusions: .none, snapshotURL: snapshot,
            eventLatency: 0.05, autosaveInterval: nil
        ))
        if blocking { engine.directoryLister = lister.list }
        return engine
    }

    private func names(_ engine: QuickSearchEngine, _ text: String) -> Set<String> {
        Set(((try? engine.search(SearchQuery(text: text)))?.hits ?? []).map(\.name))
    }

    @Test func stopDuringABlockedBuildReturnsQuickly() async throws {
        let engine = makeEngine(blocking: true)
        engine.start()
        #expect(lister.waitUntilEntered())

        let started = Date()
        engine.stop()

        #expect(Date().timeIntervalSince(started) < 1)
        #expect(engine.status.state == .stopped)
    }

    /// 끝난 뒤에 기록을 재생하면, 그동안 변경이 많았을 때 FSEvents가 전체를 다시 훑으라고만 알려 색인을 되풀이한다.
    @Test func changesDuringABuildAreCollectedByARunningStream() async throws {
        let engine = makeEngine(blocking: true)
        engine.start()
        #expect(lister.waitUntilEntered())
        let stream = try #require(engine.stream)
        #expect(stream.isRunning && engine.updater == nil)

        try tree.makeFile("content/docs/during.txt")
        try tree.remove("content/docs/plan.txt")
        lister.release()

        #expect(await eventually {
            engine.status.state == .ready && self.names(engine, "during") == ["during.txt"] && self.names(engine, "plan") == ["secret-plan.txt"]
        })
        #expect(engine.workQueue.sync { engine.stream === stream })
        engine.stop()
    }

    @Test func savesTheSnapshotAsSoonAsTheBuildIsReady() async throws {
        let engine = makeEngine(blocking: false)
        engine.start()

        #expect(await eventually { engine.status.state == .ready })
        // stop()을 부르지 않아도(앱이 죽어도) 다음 시작에 쓸 스냅샷이 있다.
        #expect(await eventually { FileManager.default.fileExists(atPath: self.snapshot.path) })
        let (loaded, _) = try IndexSnapshot.load(from: snapshot)
        #expect(loaded.count == engine.status.entryCount)
        engine.stop(saveSnapshot: false)
    }

    @Test func aFolderStillBlockedAtQuitIsRetriedAfterTheNextLaunch() async throws {
        let first = makeEngine(blocking: true)
        first.start()
        #expect(await eventually { first.status.state == .ready })
        #expect(await eventually { FileManager.default.fileExists(atPath: self.snapshot.path) })
        first.stop()

        // 다음 실행: 스냅샷에서 시작하고, 지난번에 못 읽은 폴더를 다시 읽는다(이번에는 열린다).
        let next = makeEngine(blocking: false)
        next.start()
        #expect(await eventually { next.status.state == .ready })
        #expect(next.status.loadedFromSnapshot)
        #expect(await eventually { self.names(next, "plan") == ["plan.txt", "secret-plan.txt"] })
        next.stop(saveSnapshot: false)
    }

    @Test func reportsABlockedFolderAndFillsItInWhenItOpens() async throws {
        let engine = makeEngine(blocking: true)
        engine.start()

        #expect(await eventually { engine.status.state == .ready })
        #expect(engine.status.blockedPaths == [tree.fullPath("content/protected")])
        #expect(names(engine, "plan") == ["plan.txt"])

        lister.release()

        #expect(await eventually { engine.status.blockedPaths.isEmpty })
        #expect(await eventually { self.names(engine, "plan") == ["plan.txt", "secret-plan.txt"] })
        engine.stop(saveSnapshot: false)
    }

    @Test func changesUnderAFolderThatOpensLateAreNotLost() async throws {
        try tree.makeFile("content/protected/inner/gone.txt")
        try tree.makeFile("content/protected/inner/deeper/last.txt")
        let deeper = BlockingLister(blocking: tree.fullPath("content/protected/inner/deeper"))
        defer { deeper.release() }
        let engine = makeEngine(blocking: true)
        engine.directoryLister = { [lister] in $0 == deeper.blockedPath ? deeper.list($0) : lister.list($0) }
        engine.start()
        #expect(await eventually { engine.status.state == .ready })

        // 늦게 열린 폴더를 읽어 내려가는 동안, 이미 읽은 하위 폴더가 바뀐다.
        lister.release()
        #expect(deeper.waitUntilEntered())
        try tree.makeFile("content/protected/inner/added.txt")
        try tree.remove("content/protected/inner/gone.txt")
        try tree.makeFile("content/marker.txt")
        #expect(await eventually { !self.names(engine, "marker").isEmpty })
        deeper.release()

        #expect(await eventually { self.names(engine, "added") == ["added.txt"] && self.names(engine, "gone").isEmpty })
        #expect(names(engine, "last") == ["last.txt"])
        engine.stop(saveSnapshot: false)
    }

    /// 새로 들어온 폴더를 색인하는 중(밖에서 옮겨 옴)과 있던 폴더를 다시 읽는 중(이름을 바꿈).
    @Test(arguments: ["outside/bulk", "content/bulk"])
    func quittingWhileALargeChangeIsAppliedIsQuickAndLosesNothing(source: String) async throws {
        for number in 0..<400 { try tree.makeFile("\(source)/\(number)/file-\(number).txt") }
        let moved = tree.fullPath("content/moved")
        let entered = DispatchSemaphore(value: 0)
        let first = makeEngine(blocking: false)
        first.directoryLister = { path in
            if path.hasPrefix(moved) {
                entered.signal()
                usleep(30_000)
            }
            return DirectoryScanner.list(path)
        }
        first.start()
        #expect(await eventually { first.status.state == .ready })
        try tree.move(source, "content/moved")
        #expect(await eventually { entered.wait(timeout: .now()) == .success })

        let started = Date()
        first.stop()
        #expect(Date().timeIntervalSince(started) < 1.5)

        let next = makeEngine(blocking: false)
        next.start()
        let query = SearchQuery(text: "file-", underPath: moved)
        #expect(await eventually { (try? next.search(query))?.totalCount == 400 })
        #expect(await eventually { next.index.lookup(path: self.tree.fullPath("content/bulk")) == nil })
        next.stop(saveSnapshot: false)
    }

    @Test func quittingWhileAPendingFolderIsReadKeepsItForTheNextLaunch() async throws {
        let first = makeEngine(blocking: true)
        first.start()
        #expect(await eventually { first.status.state == .ready })
        first.stop()

        // 그 폴더가 아직 열리지 않은 채 다른 변경만 반영하고 끝낸다.
        try tree.makeFile("content/while-stopped.txt")
        let second = makeEngine(blocking: true)
        second.start()
        #expect(await eventually { !self.names(second, "while-stopped").isEmpty })
        second.stop()

        let third = makeEngine(blocking: false)
        third.start()
        #expect(await eventually { self.names(third, "plan") == ["plan.txt", "secret-plan.txt"] })
        #expect(third.status.loadedFromSnapshot)
        third.stop(saveSnapshot: false)
    }
}
