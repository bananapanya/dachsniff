import Foundation
import Testing
@testable import FinderPlusCore

/// 실제 디스크(`/`)를 색인해 보는 수동 점검. `FINDERPLUS_REALDISK=1`일 때만 돈다.
/// 디스크는 읽기만 한다. 쓰는 것은 임시 폴더의 스냅샷과 `/tmp`의 표시 파일 하나(끝나면 지운다)뿐이다.
/// 숫자는 표준 출력에 `[realdisk]`로 찍는다. 디버그 빌드에서는 CPU 쪽이 몇 배 느리다(릴리스 측정은 앱의
/// `FINDERPLUS_INDEX_BENCH` 모드로 한다).
@Suite(.serialized) struct RealDiskIndexSmokeTests {
    private static let enabled = ProcessInfo.processInfo.environment["FINDERPLUS_REALDISK"] == "1"

    private func log(_ line: String) {
        print("[realdisk] " + line)
    }

    private func makeEngine(_ snapshotURL: URL) -> QuickSearchEngine {
        QuickSearchEngine(configuration: .init(roots: ["/"], snapshotURL: snapshotURL, eventLatency: 0.5))
    }

    private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let started = Date()
        try body()
        return Date().timeIntervalSince(started) * 1000
    }

    @Test(.enabled(if: enabled))
    func buildsSavesAndResumesFromSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-realdisk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshotURL = directory.appendingPathComponent("index.snapshot")

        // 1. 전체 색인. 색인하는 동안 검색 시간도 잰다.
        let engine = makeEngine(snapshotURL)
        let started = Date()
        engine.start()
        var buildSearches: [Double] = []
        var lastPrinted = Date.distantPast
        while Date().timeIntervalSince(started) < 900 {
            let status = engine.status
            if status.state == .ready { break }
            if Date().timeIntervalSince(lastPrinted) > 5 {
                let ms = try milliseconds { _ = try engine.search(SearchQuery(text: "report")) }
                buildSearches.append(ms)
                log(String(format: "%3.0fs %@ entries=%d search=%.0f ms", Date().timeIntervalSince(started),
                           IndexStatusText.describe(status), status.entryCount, ms))
                lastPrinted = Date()
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let status = engine.status
        let readyAfter = Date().timeIntervalSince(started)
        log(String(format: "ready after %.1f s (builder %.1f s): entries=%d denied=%d blocked=%d memory=%d B/entry",
                   readyAfter, status.lastBuildDuration ?? -1, status.entryCount, status.permissionDeniedCount,
                   status.blockedPaths.count, engine.index.memoryUsage / max(1, status.entryCount)))
        log("blocked (waiting for consent): \(status.blockedPaths)")
        log("denied sample: \(status.deniedPaths.prefix(6))")
        log(String(format: "search during build: max %.0f ms", buildSearches.max() ?? 0))
        #expect(status.state == .ready)
        #expect(status.entryCount > 10_000)

        // 2. 준비되자마자 저장됐는지(앱이 죽어도 남는다).
        var size = 0
        let saveDeadline = Date().addingTimeInterval(60)
        while size == 0 && Date() < saveDeadline {
            size = (try? FileManager.default.attributesOfItem(atPath: snapshotURL.path)[.size] as? Int) ?? 0
            Thread.sleep(forTimeInterval: 0.1)
        }
        log("snapshot after ready: \(size / 1_048_576) MB")
        #expect(size > 0)

        for text in ["report", "e", "finder-plus", "설계", ".swift"] {
            _ = try engine.search(SearchQuery(text: text))
            var page = SearchPage.empty
            let ms = try milliseconds { page = try engine.search(SearchQuery(text: text)) }
            log(String(format: "ready search %@: %.1f ms (%d)", text, ms, page.totalCount))
        }
        let stopMs = milliseconds { engine.stop() }
        log(String(format: "stop when ready: %.0f ms", stopMs))

        // 3. 꺼져 있는 동안 생긴 파일을 새 엔진이 스냅샷 + FSEvents 재생으로 찾는다.
        let marker = "finderplus-realdisk-marker-\(UUID().uuidString.prefix(8)).txt"
        let markerURL = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(marker)
        try Data("x".utf8).write(to: markerURL)
        defer { try? FileManager.default.removeItem(at: markerURL) }
        let resumed = makeEngine(snapshotURL)
        let resumeStarted = Date()
        resumed.start()
        var loadedFromSnapshot = false
        while resumed.status.state != .ready && Date().timeIntervalSince(resumeStarted) < 600 {
            // 그 사이 변경이 크게 합쳐져 있으면(`/` 다시 훑기) 엔진이 다시 색인할 수 있다. 읽어 들인 것은 그 전에 본다.
            loadedFromSnapshot = loadedFromSnapshot || resumed.status.loadedFromSnapshot
            Thread.sleep(forTimeInterval: 0.05)
        }
        let resumeAfter = Date().timeIntervalSince(resumeStarted)
        var found = 0
        while found == 0 && Date().timeIntervalSince(resumeStarted) < resumeAfter + 15 {
            found = try resumed.search(SearchQuery(text: marker)).totalCount
            if found == 0 { Thread.sleep(forTimeInterval: 0.1) }
        }
        log(String(format: "resume: ready after %.1f s, loadedFromSnapshot=%@, marker found=%d after %.1f s",
                   resumeAfter, "\(loadedFromSnapshot)", found, Date().timeIntervalSince(resumeStarted)))
        #expect(loadedFromSnapshot)
        #expect(resumed.status.snapshotRejection == nil)
        #expect(found == 1)
        resumed.stop(saveSnapshot: false)
    }

    @Test(.enabled(if: enabled))
    func stopDuringTheBuildReturnsPromptly() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-realdisk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let engine = makeEngine(directory.appendingPathComponent("index.snapshot"))

        engine.start()
        Thread.sleep(forTimeInterval: 8)
        let state = engine.status.state
        let stopMs = milliseconds { engine.stop() }

        log(String(format: "stop during %@: %.0f ms", "\(state)", stopMs))
        #expect(stopMs < 1000)
    }
}
