import Testing
import Foundation
@testable import FinderPlusCore

/// 실제 디스크에서 드러난 문제들: 멈추는 폴더, 멈추지 않는 `stop()`, 준비된 색인을 저장하지 않음.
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
}
