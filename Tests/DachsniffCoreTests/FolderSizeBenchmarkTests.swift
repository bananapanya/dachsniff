import Testing
import Foundation
@testable import DachsniffCore

/// 실제 색인 스냅샷으로 폴더 크기를 잰다. `DACHSNIFF_SIZE_BENCH=<index.snapshot 경로>`일 때만 돈다.
/// 앱이 쓰는 파일을 직접 읽지 말고 사본을 준다.
/// `DACHSNIFF_SIZE_BENCH=/path/to/copy swift test -c release -Xswiftc -enable-testing --filter FolderSizeBenchmark`
@Suite struct FolderSizeBenchmarkTests {
    private static let snapshotPath = ProcessInfo.processInfo.environment["DACHSNIFF_SIZE_BENCH"]

    private static func milliseconds(since start: DispatchTime) -> String {
        String(format: "%.1f", Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6)
    }

    @Test(.enabled(if: snapshotPath != nil)) func folderSizesOnRealSnapshot() throws {
        var start = DispatchTime.now()
        let (index, _) = try IndexSnapshot.load(from: URL(fileURLWithPath: Self.snapshotPath!))
        print("load: \(Self.milliseconds(since: start)) ms, entries: \(index.count)")

        start = DispatchTime.now()
        let recount = try #require(index.read { $0.computeSubtreeTotals() })
        print("full recount (once at load): \(Self.milliseconds(since: start)) ms")
        #expect(index.read { $0.subtreeAllocated } == recount)

        // 깊은 폴더에 파일을 넣고 지우는 비용(상위 폴더들에 차이를 더한다).
        let deepest = index.read { store -> IndexStore.ID in
            var best = store.roots[0]
            for slot in 0..<store.slotCount where store.isLive(IndexStore.ID(slot))
                && store.entryFlags(IndexStore.ID(slot)).contains(.directory)
                && store.depth[slot] > store.depth[Int(best)] { best = IndexStore.ID(slot) }
            return best
        }
        start = DispatchTime.now()
        for step in 0..<10_000 {
            let id = index.insert(name: "bench-\(step)", under: deepest, isDirectory: false, size: 4_096)!
            index.remove(id)
        }
        print("10k insert+remove at depth \(index.read { $0.depth[Int(deepest)] }): \(Self.milliseconds(since: start)) ms")

        let table = index.folderSizes()
        let path = try #require(index.path(of: index.read { $0.roots[0] }))
        start = DispatchTime.now()
        let size = table.size(ofFolderAt: path)
        print("lookup \(path): \(size ?? -1) bytes in \(Self.milliseconds(since: start)) ms")
    }
}
