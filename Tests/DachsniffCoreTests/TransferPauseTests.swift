import Foundation
import Testing
@testable import DachsniffCore

@Suite final class TransferPauseTests {
    private let box: FileOperationSandbox

    init() throws { box = try FileOperationSandbox() }

    @Test func transferRateExcludesPauseAndIsOnlyShownWhileRunning() {
        var estimator = RemainingTimeEstimator()
        var progress = FileOperationProgress()
        progress.totalBytes = 100_000_000
        let start = Date()
        estimator.record(progress, state: .running, at: start)
        progress.completedBytes = 20_000_000
        estimator.record(progress, state: .running, at: start.addingTimeInterval(2))
        estimator.record(progress, state: .paused, at: start.addingTimeInterval(3))
        #expect(estimator.bytesPerSecond == nil)
        estimator.record(progress, state: .running, at: start.addingTimeInterval(303))
        progress.completedBytes = 30_000_000
        estimator.record(progress, state: .running, at: start.addingTimeInterval(304))
        #expect(estimator.bytesPerSecond == 10_000_000)
        let row = OperationRowModel(id: 1, title: "복사", state: .running, progress: progress,
                                    bytesPerSecond: estimator.bytesPerSecond, isTransfer: true)
        #expect(row.detailText.contains("10MB/s"))
    }

    /// 첫 데이터 조각에서 멈춘다. 임시 파일을 실제로 쓰도록 APFS 즉시 복제는 끈다.
    private func startPaused(_ results: Recorder<FileOperationResult>, moving: Bool = false) throws -> FileOperationID {
        let file = try box.file("source/big.bin")
        try Data(repeating: 0x41, count: 8 << 20).write(to: file)
        let destination = try box.folder("out")
        let queue = box.queue
        var options = FileOperationOptions(defaultConflictAction: .replace)
        options.tuning.allowsCloning = false
        options.tuning.forcesCrossVolumeMoves = moving
        var paused = false
        options.tuning.onDataChunk = {
            guard !paused, let id = queue.snapshots.first?.id else { return }
            paused = true
            queue.pause(id)
        }
        let operation: FileOperation = moving ? .move([file], to: destination) : .copy([file], to: destination)
        return queue.add(operation, options: options) { results.append($0) }
    }

    @Test func batchHoldsRunningAndQueuedTransfersAndResumesInOrder() async throws {
        let results = Recorder<FileOperationResult>()
        let queue = box.queue
        defer { queue.cancelAll() }
        let first = try startPaused(results)
        try #require(await waitUntil { queue.snapshots.first?.state == .paused })
        let paused = try #require(queue.snapshots.first?.progress)
        #expect(paused.completedBytes > 0)
        let other = try box.file("other.txt")
        let second = queue.add(.copy([other], to: box.url("out"))) { results.append($0) }
        let pending = try #require(queue.snapshots.last)
        #expect(OperationRowModel(snapshot: pending).canTogglePause)
        queue.pauseTransfers()
        queue.pauseTransfers()
        let held = try #require(queue.snapshots.last)
        #expect(!held.hasStarted && held.state == .paused)
        #expect(OperationRowModel(snapshot: held).detailText == "시작 전 일시 정지됨")
        try await Task.sleep(nanoseconds: 80_000_000)
        #expect(queue.snapshots.first?.progress == paused)
        #expect(!box.exists("out/big.bin") && !box.exists("out/other.txt"))
        queue.resumeTransfers()
        try #require(await waitUntil { results.values.count == 2 })
        #expect(results.values.map(\.id) == [first, second])
        #expect(results.values.allSatisfy { $0.failures.isEmpty && $0.outcome == .completed })
        #expect(try Data(contentsOf: box.url("source/big.bin")) == Data(contentsOf: box.url("out/big.bin")))
        #expect(results.values.first?.progress.completedBytes == 8 << 20)
        #expect(box.read("out/other.txt") == "내용")
        #expect(box.leftovers(in: "out").isEmpty)
    }

    @Test func cancelledWhilePausedRemovesOnlyThePartialCopy() async throws {
        let results = Recorder<FileOperationResult>()
        let queue = box.queue
        defer { queue.cancelAll() }
        try box.file("out/big.bin", "기존 파일")
        let id = try startPaused(results)
        try #require(await waitUntil { queue.snapshots.first?.state == .paused })
        queue.cancel(id)
        try #require(await waitUntil { results.values.count == 1 })
        #expect(results.values.first?.outcome == .cancelled)
        #expect(box.read("out/big.bin") == "기존 파일")
        #expect(box.leftovers(in: "out").isEmpty)
        #expect(FileSystemPrimitives.fileSize(box.url("source/big.bin")) == 8 << 20)
    }

    @Test func changedSourceIsNotRemovedOnResumingAMove() async throws {
        let results = Recorder<FileOperationResult>()
        let queue = box.queue
        defer { queue.cancelAll() }
        let id = try startPaused(results, moving: true)
        try #require(await waitUntil { queue.snapshots.first?.state == .paused })
        try Data("다른 원본".utf8).write(to: box.url("source/big.bin"), options: .atomic)
        queue.resume(id)
        try #require(await waitUntil { results.values.count == 1 })
        #expect(results.values.first?.failures.first?.kind == .itemChanged)
        #expect(box.read("source/big.bin") == "다른 원본")
        #expect(box.names(in: "out").isEmpty)
    }

    @Test func changedDestinationIsNotDisplacedOnResume() async throws {
        let results = Recorder<FileOperationResult>()
        let queue = box.queue
        defer { queue.cancelAll() }
        try box.file("out/big.bin", "이전 파일")
        let id = try startPaused(results)
        try #require(await waitUntil { queue.snapshots.first?.state == .paused })
        try box.file("out/big.bin", "정지 중 편집한 파일")
        queue.resume(id)
        try #require(await waitUntil { results.values.count == 1 })
        #expect(results.values.first?.failures.first?.kind == .itemChanged)
        #expect(box.read("out/big.bin") == "정지 중 편집한 파일")
        #expect(box.leftovers(in: "out").isEmpty)
    }

    @Test func holdingOneQueuedCopyLetsAnotherProceed() async throws {
        let gate = ConflictGate()
        let queue = box.queue
        defer { queue.cancelAll() }
        let folder = try box.folder("out")
        let a = try box.file("a")
        try box.file("out/a")
        queue.add(.copy([a], to: folder), options: FileOperationOptions(conflictResolver: gate.resolver))
        try #require(await waitUntil { gate.wasAsked })
        let held = queue.add(.copy([try box.file("b")], to: folder))
        queue.pauseTransfers()
        #expect(queue.snapshots.first?.state == .waitingForConflict)
        queue.add(.copy([try box.file("c")], to: folder))
        gate.open()
        try #require(await waitUntil { queue.snapshots.count == 1 && box.exists("out/c") })
        #expect(!box.exists("out/b"))
        queue.resume(held)
        try #require(await waitUntil { !queue.hasUnfinishedOperations })
        #expect(box.exists("out/b"))
    }

    @Test func preflightChecksDuringOneLargeFolder() throws {
        let folder = try box.folder("items")
        for i in 0..<300 { try box.file("items/\(i)") }
        var checks = 0
        #expect(throws: FileOperationCancelled.self) {
            try FilePreflight.measure(folder) {
                checks += 1
                if checks == 2 { throw FileOperationCancelled() }
            }
        }
        #expect(checks == 2)
    }
}
