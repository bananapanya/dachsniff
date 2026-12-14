import Darwin
import Foundation
import Testing
@testable import DachsniffCore

/// 임시 트리만 감시한다. DACHSNIFF_SESSION_BENCH=1로 단독 실행한다.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["DACHSNIFF_SESSION_BENCH"] == "1"))
struct SearchSessionPerformanceTests {
    @Test func liveSession() async throws {
        let tree = try TemporaryTree("session")
        for d in 0..<100 {
            try tree.makeDirectory("d\(d)")
            for f in 0..<200 { try Data().write(to: tree.url("d\(d)/record\(f).txt")) }
        }
        let engine = QuickSearchEngine(configuration: .init(
            roots: [tree.path], exclusions: .none, eventLatency: 0.15, autosaveInterval: nil))
        engine.start()
        defer { engine.stop(saveSnapshot: false) }
        try #require(await eventually { engine.status.state == .ready })
        let ready = usage()
        let initial = engine.index.memoryUsage
        try await Task.sleep(nanoseconds: 10_000_000_000)
        let idle = usage()
        for cycle in 0..<50 {
            let dir = "d\(cycle)"
            for f in 0..<20 {
                try Data([1]).write(to: tree.url("\(dir)/session\(f).txt"))
            }
            let page = try engine.search(SearchQuery(text: "record17"))
            #expect(page.totalCount == 1_100)
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        try #require(await eventually { engine.index.count == 21_100 })
        let matches = try engine.search(SearchQuery(text: "session"))
        #expect(matches.totalCount == 1_000)
        let final = usage()
        print(String(format: "[refresh] idle10sCPU=%.4f active50sCPU=%.3f indexBytes=%d->%d peakRSS=%.1fMiB",
                     idle.cpu - ready.cpu, final.cpu - idle.cpu, initial, engine.index.memoryUsage, final.peak))
    }

    @Test func growingIndexAndRepeatedUpdates() throws {
        let index = FileIndex()
        let root = index.addRoot(path: "/fixture")
        for i in 0..<250_000 { _ = index.insert(name: "record\(i).txt", under: root, isDirectory: false) }
        index.compact()
        let initial = index.memoryUsage
        for i in 0..<5_000 { _ = index.insert(name: "session\(i).txt", under: root, isDirectory: false) }
        #expect(index.count == 255_000)
        let tree = try TemporaryTree("repeat")
        try tree.makeFile("same.txt", bytes: 10)
        let live = FileIndex()
        IndexBuilder(index: live, exclusions: .none).build(roots: [tree.path])
        let updater = IndexUpdater(index: live, exclusions: .none)
        let path = tree.fullPath("same.txt")
        let start = usage()
        for id in 1...30_000 {
            updater.apply([FileEvent(path: path, flags: .modified, id: UInt64(id), inode: nil)])
        }
        let end = usage()
        #expect(updater.lastEventID == 30_000)
        print(String(format: "[refresh] growthBytes=%d->%d updatesCPU=%.3f peakRSS=%.1fMiB",
                     initial, index.memoryUsage, end.cpu - start.cpu, end.peak))
    }

    private func usage() -> (cpu: Double, peak: Double) {
        var value = rusage()
        getrusage(RUSAGE_SELF, &value)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return (seconds(value.ru_utime) + seconds(value.ru_stime), Double(value.ru_maxrss) / 1_048_576)
    }
}
