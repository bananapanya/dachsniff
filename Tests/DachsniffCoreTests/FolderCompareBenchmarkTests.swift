import Foundation
import Testing
@testable import DachsniffCore

/// 큰 폴더에서의 비교 속도. `DACHSNIFF_COMPARE_BENCH=<왼쪽>:<오른쪽>`일 때만 돌고, 폴더를 읽기만 한다. 경로는 출력하지 않는다.
///
/// ```bash
/// DACHSNIFF_COMPARE_BENCH=/a:/b swift test -c release -Xswiftc -enable-testing --filter FolderCompareBenchmarkTests
/// ```
@Suite struct FolderCompareBenchmarkTests {
    private static let folders = ProcessInfo.processInfo.environment["DACHSNIFF_COMPARE_BENCH"]?.split(separator: ":").map(String.init)

    @Test(.enabled(if: folders?.count == 2)) func comparesLargeFolders() throws {
        let folders = try #require(Self.folders)
        for checksContents in [false, true] {
            let start = Date()
            var result = try #require(try FolderComparer(
                left: URL(fileURLWithPath: folders[0]), right: URL(fileURLWithPath: folders[1]), checksContents: checksContents
            ).run())
            let listed = Date()
            if checksContents { result.checkContents() }
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            print(String(
                format: "[compare%@] 항목 %d개, 다른 항목 %d개, 읽지 못한 폴더 %d개, 목록 %.2f초, 내용 %.2f초, 최대 메모리 %dMB",
                checksContents ? ", 내용까지" : "", result.examinedCount, result.rows.count, result.unreadCount,
                listed.timeIntervalSince(start), Date().timeIntervalSince(listed), usage.ru_maxrss >> 20))
        }
    }
}
