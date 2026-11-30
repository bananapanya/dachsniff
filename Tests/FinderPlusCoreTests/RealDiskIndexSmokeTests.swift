import Foundation
import Testing
@testable import FinderPlusCore

/// 실제 디스크(`/`)를 색인해 보는 수동 점검. `FINDERPLUS_REALDISK=1`일 때만 돈다.
/// 읽기만 하고, 스냅샷은 임시 폴더에 쓴 뒤 지운다.
@Suite struct RealDiskIndexSmokeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FINDERPLUS_REALDISK"] == "1"))
    func indexesRootVolume() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-realdisk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshotURL = directory.appendingPathComponent("index.snapshot")

        let engine = QuickSearchEngine(configuration: .init(roots: ["/"], snapshotURL: snapshotURL))
        let started = Date()
        engine.start()

        var lastPrinted = Date.distantPast
        while Date().timeIntervalSince(started) < 600 {
            let status = engine.status
            if case .ready = status.state { break }
            if Date().timeIntervalSince(lastPrinted) > 5 {
                print("[realdisk] \(Int(Date().timeIntervalSince(started)))s state=\(status.state) entries=\(status.entryCount)")
                lastPrinted = Date()
            }
            Thread.sleep(forTimeInterval: 0.25)
        }

        let status = engine.status
        print("[realdisk] final state=\(status.state) entries=\(status.entryCount) denied=\(status.permissionDeniedCount) build=\(String(describing: status.lastBuildDuration)) elapsed=\(Date().timeIntervalSince(started))")
        print("[realdisk] denied sample: \(status.deniedPaths.prefix(8))")

        let page = try engine.search(SearchQuery(text: "Applications", limit: 5))
        print("[realdisk] search 'Applications': total=\(page.totalCount) elapsed=\(page.elapsed) first=\(page.hits.prefix(3).map(\.path))")
        let home = try engine.search(SearchQuery(text: "finder-plus", limit: 5))
        print("[realdisk] search 'finder-plus': total=\(home.totalCount) first=\(home.hits.prefix(3).map(\.path))")

        let stopStarted = Date()
        engine.stop(saveSnapshot: true)
        let size = (try? FileManager.default.attributesOfItem(atPath: snapshotURL.path)[.size] as? Int) ?? -1
        print("[realdisk] stop+save took \(Date().timeIntervalSince(stopStarted))s snapshot bytes=\(size) saveError=\(String(describing: engine.status.lastSaveError))")

        #expect(status.entryCount > 10_000)
        #expect(size > 0)
    }
}
