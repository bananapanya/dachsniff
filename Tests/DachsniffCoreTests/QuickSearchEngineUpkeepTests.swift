import Testing
import Foundation
@testable import DachsniffCore

/// 켜 둔 동안과 다시 켤 때 색인을 성하게 유지하는 일: 저장 간격, 오래된 색인 다시 만들기, 남은 임시 파일.
@Suite final class QuickSearchEngineUpkeepTests {
    private let tree: TemporaryTree
    private let snapshot: URL

    init() throws {
        tree = try TemporaryTree("engine-upkeep")
        snapshot = tree.url("state/index.fpix")
        try tree.makeFile("content/docs/plan.txt")
    }

    private func makeEngine(autosaveInterval: TimeInterval? = nil) -> QuickSearchEngine {
        QuickSearchEngine(configuration: .init(
            roots: [tree.fullPath("content")], exclusions: .none, snapshotURL: snapshot,
            eventLatency: 0.05, autosaveInterval: autosaveInterval
        ))
    }

    private func has(_ relative: String, in engine: QuickSearchEngine) -> Bool {
        engine.index.lookup(path: tree.fullPath(relative)) != nil
    }

    /// 디스크에 없는 `content/ghost.txt`가 든 스냅샷을 남긴다. 다시 훑어야만 사라진다.
    private func saveSnapshotWithGhost(lastFullScan: Date?) async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.stop()
        var (index, info) = try IndexSnapshot.load(from: snapshot)
        let content = try #require(index.lookup(path: tree.fullPath("content")))
        index.insert(name: "ghost.txt", under: content, isDirectory: false)
        info.lastFullScan = lastFullScan
        try IndexSnapshot.save(index, info: info, to: snapshot)
    }

    /// nil은 언제 훑었는지 적혀 있지 않은 스냅샷이다.
    @Test(arguments: [nil, 15] as [Double?]) func anIndexNotScannedForTwoWeeksIsRebuilt(daysAgo: Double?) async throws {
        try await saveSnapshotWithGhost(lastFullScan: daysAgo.map { Date(timeIntervalSinceNow: -$0 * 24 * 3600) })

        let engine = makeEngine(autosaveInterval: 0.1)
        engine.start()

        #expect(await eventually { engine.status.lastBuildDuration != nil && engine.status.state == .ready })
        #expect(engine.status.snapshotRejection == nil)
        #expect(has("content/docs/plan.txt", in: engine))
        #expect(!has("content/ghost.txt", in: engine))
        engine.stop()
        let scanned = try #require(try IndexSnapshot.load(from: snapshot).info.lastFullScan)
        #expect(Date().timeIntervalSince(scanned) < 3600)
    }

    @Test func savingDoesNotCountAsAFullScan() async throws {
        let yesterday = Date(timeIntervalSinceNow: -24 * 3600)
        try await saveSnapshotWithGhost(lastFullScan: yesterday)

        let engine = makeEngine(autosaveInterval: 0.1)
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        try tree.makeFile("content/added.txt")

        // 바뀐 것은 저장하지만 다시 훑지는 않는다.
        let added = tree.fullPath("content/added.txt")
        #expect(await eventually { (try? IndexSnapshot.load(from: self.snapshot))?.index.lookup(path: added) != nil })
        #expect(has("content/ghost.txt", in: engine))
        #expect(engine.status.lastBuildDuration == nil)
        engine.stop()
        let scanned = try #require(try IndexSnapshot.load(from: snapshot).info.lastFullScan)
        #expect(abs(scanned.timeIntervalSince(yesterday)) < 1)
    }

    @Test func savesAtMostEverySixHoursWhileRunning() {
        #expect(QuickSearchEngine.Configuration(roots: ["/"]).autosaveInterval == 21_600)
    }

    @Test func startingRemovesHalfWrittenSnapshots() async throws {
        try tree.makeFile("state/.index.fpix.0F0E.tmp", bytes: 100)
        try tree.makeFile("state/.layout.json.0F0E.tmp", bytes: 100)

        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.stop()

        let names = try FileManager.default.contentsOfDirectory(atPath: tree.fullPath("state")).sorted()
        #expect(names == [".layout.json.0F0E.tmp", "index.fpix"])
    }

    /// 디스크가 바쁜 동안에는 전체를 다시 훑으라는 알림이 이어진다.
    private func rescanEverything(_ engine: QuickSearchEngine, times: Int) {
        let flags: FileEventFlags = [.mustScanSubDirs, .userDropped]
        let event = FileEvent(path: tree.fullPath("content"), flags: flags, id: FileEventStream.currentEventID + 1)
        engine.workQueue.sync { for _ in 0..<times { engine.handle([event]) } }
    }

    @Test func largeRescansBecomeOneBuild() async throws {
        let engine = makeEngine()
        engine.fullScanSpacing = 0.5
        engine.start()
        #expect(await eventually { engine.status.state == .ready })

        let first = engine.index
        rescanEverything(engine, times: 3)
        #expect(await eventually { engine.index !== first && engine.status.state == .ready })
        let second = engine.index
        try await Task.sleep(nanoseconds: 800_000_000)
        #expect(engine.index === second)
        engine.stop()
    }

    /// 앞선 색인에서 얼마 지나지 않았으면 기다린다. 그동안 온 변경은 반영하고, 그대로 끝나면 다음에 켰을 때 색인한다.
    @Test func aLargeRescanSoonAfterABuildWaits() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.saveSnapshot()
        #expect(try IndexSnapshot.load(from: snapshot).info.lastFullScan != nil)

        let first = engine.index
        rescanEverything(engine, times: 1)
        try tree.makeFile("content/after.txt")
        #expect(await eventually { self.has("content/after.txt", in: engine) })
        #expect(engine.index === first)
        engine.stop()
        #expect(try IndexSnapshot.load(from: snapshot).info.lastFullScan == nil)
    }
}
