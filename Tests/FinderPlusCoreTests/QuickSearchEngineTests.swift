import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class QuickSearchEngineTests {
    private let tree: TemporaryTree
    private let snapshot: URL
    private let content: String

    init() throws {
        tree = try TemporaryTree("engine")
        content = tree.fullPath("content")
        snapshot = tree.url("state/index.fpix")
        try tree.makeFile("content/Projects/퀵서치 설계.md".decomposedStringWithCanonicalMapping)
        try tree.makeFile("content/Projects/notes.txt")
        try tree.makeFile("content/archive/old-notes.txt")
    }

    private func makeEngine(exclusions: IndexExclusions = .none) -> QuickSearchEngine {
        QuickSearchEngine(configuration: .init(
            roots: [content], exclusions: exclusions, snapshotURL: snapshot,
            eventLatency: 0.05, autosaveInterval: nil
        ))
    }

    private func names(_ engine: QuickSearchEngine, _ text: String) throws -> Set<String> {
        Set(try engine.search(SearchQuery(text: text)).hits.map(\.name))
    }

    private func waitReady(_ engine: QuickSearchEngine) async -> Bool {
        await eventually { engine.status.state == .ready }
    }

    @Test func buildsSearchesFollowsChangesAndResumesFromSnapshot() async throws {
        let engine = makeEngine()
        let states = StateRecorder()
        let observation = engine.observeStatus(on: DispatchQueue(label: "test.status")) { states.record($0.state) }
        engine.start()

        #expect(await waitReady(engine))
        #expect(try names(engine, "퀵서치").count == 1)
        #expect(try names(engine, "notes") == ["notes.txt", "old-notes.txt"])
        #expect(engine.status.entryCount == 5)
        #expect(!engine.status.loadedFromSnapshot)
        #expect(states.sawBuilding)

        try tree.makeFile("content/live-added.txt")
        #expect(await eventually { (try? self.names(engine, "live-added")) == ["live-added.txt"] })

        engine.stop()
        #expect(engine.status.state == .stopped)
        #expect(FileManager.default.fileExists(atPath: snapshot.path))
        observation.cancel()

        // 꺼져 있는 동안의 변경은 다음 시작 때 FSEvents 기록에서 재생한다.
        try tree.remove("content/archive/old-notes.txt")
        try tree.makeFile("content/while-stopped.txt")

        let resumed = makeEngine()
        resumed.start()
        #expect(await waitReady(resumed))
        #expect(resumed.status.loadedFromSnapshot)
        #expect(resumed.status.snapshotRejection == nil)
        #expect(await eventually { (try? self.names(resumed, "while-stopped")) == ["while-stopped.txt"] })
        #expect(try names(resumed, "notes") == ["notes.txt"])
        resumed.stop(saveSnapshot: false)
    }

    @Test func rebuildsWhenTheSnapshotDoesNotMatchTheConfiguration() async throws {
        let first = makeEngine()
        first.start()
        #expect(await waitReady(first))
        first.stop()

        let changed = makeEngine(exclusions: IndexExclusions(directoryNames: ["archive"]))
        changed.start()
        #expect(await waitReady(changed))

        #expect(!changed.status.loadedFromSnapshot)
        #expect(changed.status.snapshotRejection == .configurationChanged)
        #expect(try names(changed, "notes") == ["notes.txt"])
        changed.stop(saveSnapshot: false)
    }

    @Test func rebuildsFromACorruptSnapshot() async throws {
        try tree.makeFile("state/index.fpix", bytes: 100)

        let engine = makeEngine()
        engine.start()
        #expect(await waitReady(engine))

        #expect(engine.status.snapshotRejection == .badMagic)
        #expect(try names(engine, "notes").count == 2)
        engine.stop(saveSnapshot: false)
    }

    @Test func searchLatestOnlyDeliversTheNewestQuery() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await waitReady(engine))
        let delivered = StateRecorder()
        let queue = DispatchQueue(label: "test.search")

        // 첫 결과가 두 번째 검색 전에 전달되지 않도록 전달 큐를 잠시 멈춘다.
        queue.suspend()
        let first = engine.searchLatest(SearchQuery(text: "notes"), on: queue) { delivered.recordText("first:\($0.totalCount)") }
        engine.searchLatest(SearchQuery(text: "퀵서치"), on: queue) { delivered.recordText("second:\($0.totalCount)") }
        queue.resume()

        #expect(await eventually { delivered.texts.contains("second:1") })
        #expect(first.isCancelled)
        #expect(!delivered.texts.contains { $0.hasPrefix("first") })
        engine.stop(saveSnapshot: false)
    }
}

final class StateRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [QuickSearchEngine.State] = []
    private var strings: [String] = []

    func record(_ state: QuickSearchEngine.State) {
        lock.lock()
        states.append(state)
        lock.unlock()
    }

    func recordText(_ text: String) {
        lock.lock()
        strings.append(text)
        lock.unlock()
    }

    var sawBuilding: Bool {
        lock.lock()
        defer { lock.unlock() }
        return states.contains { if case .building = $0 { return true } else { return false } }
    }

    var texts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return strings
    }
}
