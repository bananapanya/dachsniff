import Darwin
import Foundation
import Testing
@testable import DachsniffCore

/// 자체 색인의 폴더 재검사만 잰다. 파일 생성과 최초 색인은 CPU·경과 시간에서 제외한다.
/// DACHSNIFF_REFRESH_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter IndexRefreshPerformanceTests
@Suite struct IndexRefreshPerformanceTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DACHSNIFF_REFRESH_BENCH"] == "1"))
    func repeatedSubtreeEvents() throws {
        let tree = try TemporaryTree("refresh")
        for i in 0..<1_000 {
            try tree.makeDirectory("자료/d\(i)")
            for j in 0..<8 {
                try Data().write(to: tree.url("자료/d\(i)/name\(j).txt"))
            }
        }
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])
        let updater = IndexUpdater(index: index, exclusions: .none)
        let path = CanonicalPath.resolve(tree.fullPath("자료"))
        let before = index.changeCount
        let initial = usage()
        let start = ProcessInfo.processInfo.systemUptime
        var checked = 0
        for id in 1...10 {
            let event = FileEvent(path: path, flags: .mustScanSubDirs, id: UInt64(id), inode: nil)
            checked += updater.apply([event]).rescannedDirectories
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        let final = usage()
        #expect(checked == 10_010)
        #expect(index.count == 9_001)
        print(String(format: "[refresh] checked=%d wall=%.3fs cpu=%.3fs peakRSS=%.1fMiB writes=%d",
                     checked, elapsed, final.cpu - initial.cpu, final.peak, index.changeCount - before))
    }

    private func usage() -> (cpu: Double, peak: Double) {
        var value = rusage()
        getrusage(RUSAGE_SELF, &value)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return (seconds(value.ru_utime) + seconds(value.ru_stime), Double(value.ru_maxrss) / 1_048_576)
    }
}
