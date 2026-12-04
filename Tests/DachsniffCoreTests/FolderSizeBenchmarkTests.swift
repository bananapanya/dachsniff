import Testing
import Foundation
@testable import DachsniffCore

/// 실제 색인 스냅샷으로 폴더 크기 세기를 잰다. `DACHSNIFF_SIZE_BENCH=<index.snapshot 경로>`일 때만 돈다.
/// 앱이 쓰는 파일을 직접 읽지 말고 사본을 준다.
/// `DACHSNIFF_SIZE_BENCH=/path/to/copy swift test -c release -Xswiftc -enable-testing --filter FolderSizeBenchmark`
@Suite struct FolderSizeBenchmarkTests {
    private static let snapshotPath = ProcessInfo.processInfo.environment["DACHSNIFF_SIZE_BENCH"]

    @Test(.enabled(if: snapshotPath != nil)) func folderSizesOnRealSnapshot() throws {
        let (index, _) = try IndexSnapshot.load(from: URL(fileURLWithPath: Self.snapshotPath!))
        print("entries: \(index.count), slots: \(index.read { $0.slotCount })")
        for run in 1...3 {
            let start = DispatchTime.now()
            let table = index.folderSizes()
            let total = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
            print("run \(run): folderSizes \(String(format: "%.0f", total)) ms, current: \(table.isCurrent)")
        }
    }
}
