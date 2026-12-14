import Testing
import Foundation
@testable import DachsniffCore

@Suite final class FolderSizeCalculatorTests {
    private let tree: SystemTempTree

    init() throws {
        tree = try SystemTempTree()
    }

    private func finished(_ result: FolderSizeResult) throws -> FolderSizeTotals {
        guard case .finished(let totals) = result else {
            Issue.record("끝나야 하는데 취소됨")
            throw CancellationError()
        }
        return totals
    }

    @Test func sumsKnownTree() throws {
        try tree.file("a.bin", bytes: 10)
        try tree.file("sub/b.bin", bytes: 20)
        try tree.file("sub/deep/c.bin", bytes: 30)
        try tree.file(".hidden", bytes: 5)

        let totals = try finished(FolderSizeCalculator.calculate(tree.root))

        // 파일 4개 + 폴더 2개(sub, sub/deep). 시작 폴더는 세지 않는다.
        #expect(totals.itemCount == 6)
        #expect(totals.logicalBytes == 65)
        #expect(totals.bytesOnDisk >= 65)
        #expect(totals.bytesOnDisk % 512 == 0)
        #expect(totals.unreadableCount == 0)
    }

    @Test func listingMatchesIndexedAllocationWithoutFollowingLinks() throws {
        try tree.file("sub/hello", bytes: 16_384)
        try tree.file(".hidden", bytes: 1)
        let root = CanonicalPath.resolve(tree.root.path)
        try FileManager.default.createSymbolicLink(atPath: root + "/loop", withDestinationPath: root)
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: .none).build(roots: [root])
        let totals = try finished(FolderSizeCalculator.calculate(tree.root, forListing: true))
        #expect(totals.unreadableCount == 0)
        #expect(totals.bytesOnDisk == index.folderSizes().size(ofFolderAt: root))
    }

    @Test func emptyFolderIsZero() throws {
        let totals = try finished(FolderSizeCalculator.calculate(tree.root))

        #expect(totals == FolderSizeTotals())
    }

    @Test func doesNotFollowSymlinks() throws {
        let outside = try SystemTempTree()
        try outside.file("huge.bin", bytes: 100_000)
        let link = tree.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside.root)
        try tree.file("own.bin", bytes: 7)

        let totals = try finished(FolderSizeCalculator.calculate(tree.root))

        // 링크는 항목 하나로 세고, 크기는 링크 자신(대상 경로 길이)만 더한다.
        #expect(totals.itemCount == 2)
        #expect(totals.logicalBytes == 7 + Int64(outside.root.path.utf8.count))
    }

    @Test func symlinkAsRootCountsAsSingleItem() throws {
        let outside = try SystemTempTree()
        try outside.file("huge.bin", bytes: 100_000)
        let link = tree.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside.root)

        let totals = try finished(FolderSizeCalculator.calculate(link))

        #expect(totals.itemCount == 0)
        #expect(totals.logicalBytes == Int64(outside.root.path.utf8.count))
    }

    @Test func toleratesUnreadableChildren() throws {
        guard geteuid() != 0 else { return }
        try tree.file("ok.bin", bytes: 10)
        let locked = try tree.folder("locked")
        try tree.file("locked/inside.bin", bytes: 999)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)

        let totals = try finished(FolderSizeCalculator.calculate(tree.root))

        #expect(totals.unreadableCount == 1)
        #expect(totals.logicalBytes == 10)
        #expect(totals.itemCount == 2)
    }

    @Test func missingRootCountsAsUnreadable() throws {
        let totals = try finished(FolderSizeCalculator.calculate(tree.root.appendingPathComponent("nope")))

        #expect(totals.unreadableCount == 1)
        #expect(totals.itemCount == 0)
    }

    @Test func cancellationStopsWalkAndKeepsPartialTotals() throws {
        for index in 0..<50 { try tree.file("f\(index).bin", bytes: 1) }
        var cancelled = false
        var reports = 0

        let result = FolderSizeCalculator.calculate(
            tree.root,
            progressInterval: 0,
            isCancelled: { cancelled },
            onProgress: { totals in
                reports += 1
                if totals.itemCount >= 5 { cancelled = true }
            }
        )

        guard case .cancelled(let totals) = result else {
            Issue.record("취소 결과여야 함")
            return
        }
        #expect(totals.itemCount >= 5 && totals.itemCount < 50)
        #expect(reports >= 1)
    }

    @Test func reportsRunningTotalsBeforeFinish() throws {
        for index in 0..<20 { try tree.file("f\(index).bin", bytes: 2) }
        var snapshots: [FolderSizeTotals] = []

        let result = FolderSizeCalculator.calculate(tree.root, progressInterval: 0, onProgress: { snapshots.append($0) })

        let totals = try finished(result)
        #expect(!snapshots.isEmpty)
        #expect(snapshots.map(\.itemCount) == snapshots.map(\.itemCount).sorted())
        #expect(totals.itemCount == 20 && totals.logicalBytes == 40)
    }

    @Test func asyncStartDeliversFinalResultOnce() async throws {
        try tree.file("a.bin", bytes: 11)
        try tree.file("d/b.bin", bytes: 22)
        let queue = DispatchQueue(label: "folder-size-test")

        let result = await withCheckedContinuation { continuation in
            FolderSizeCalculator().start(tree.root, callbackQueue: queue, onProgress: { _ in }) {
                continuation.resume(returning: $0)
            }
        }

        let totals = try finished(result)
        #expect(totals.itemCount == 3 && totals.logicalBytes == 33)
    }

    @Test func asyncCancelStillCompletesExactlyOnce() async throws {
        for index in 0..<200 { try tree.file("f\(index).bin", bytes: 1) }
        let queue = DispatchQueue(label: "folder-size-cancel-test")
        let box = CompletionBox()

        let result = await withCheckedContinuation { continuation in
            let task = FolderSizeCalculator().start(tree.root, callbackQueue: queue, onProgress: { _ in }) {
                box.count += 1
                continuation.resume(returning: $0)
            }
            task.cancel()
            #expect(task.isCancelled)
        }
        // 이어서 불리는 콜백이 없는지 잠시 뒤 확인한다(큐가 직렬이므로 동기화됨).
        queue.sync {}

        #expect(box.count == 1)
        switch result {
        case .cancelled(let totals): #expect(totals.itemCount <= 200)
        case .finished(let totals): #expect(totals.itemCount == 200)
        }
    }

    private final class CompletionBox: @unchecked Sendable {
        var count = 0
    }
}
