import Testing
import Foundation
@testable import DachsniffCore

@Suite final class FileOperationQueueTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    /// 대상에 같은 이름을 미리 두어, 문을 열 때까지 충돌 질문에서 멈춰 있는 복사를 넣는다.
    private func addBlockedCopy(_ gate: ConflictGate, completion: @escaping (FileOperationResult) -> Void) throws -> FileOperationID {
        let source = try sandbox.file("blocked/src/a.txt", "새것")
        try sandbox.file("blocked/dest/a.txt", "헌것")
        return sandbox.queue.add(
            .copy([source], to: sandbox.url("blocked/dest")),
            options: FileOperationOptions(conflictResolver: gate.resolver),
            completion: completion
        )
    }

    private func bigFile(_ path: String, megabytes: Int = 32) throws -> URL {
        let url = sandbox.url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: megabytes << 20).write(to: url)
        return url
    }

    // MARK: - 순서

    @Test func runsHeavyOperationsOnSameVolumeInOrder() async throws {
        let gate = ConflictGate(answer: ConflictResolution(.skip))
        let order = Recorder<String>()
        let first = try addBlockedCopy(gate) { _ in order.append("first") }
        let source = try sandbox.file("b.txt")
        let dest = try sandbox.folder("dest")
        let second = sandbox.queue.add(.copy([source], to: dest)) { _ in order.append("second") }
        let third = sandbox.queue.add(.duplicate([source])) { _ in order.append("third") }

        let states = sandbox.queue.snapshots.map(\.state)
        #expect(sandbox.queue.snapshots.map(\.id) == [first, second, third])
        #expect(states[1] == .pending && states[2] == .pending)
        #expect(await waitUntil { gate.wasAsked })
        #expect(sandbox.queue.snapshots.first?.state == .waitingForConflict)

        gate.open()

        #expect(await waitUntil { order.values.count == 3 })
        #expect(order.values == ["first", "second", "third"])
        #expect(sandbox.queue.snapshots.isEmpty)
    }

    @Test func immediateOperationsDoNotWaitBehindCopies() async throws {
        let gate = ConflictGate()
        let finished = Recorder<String>()
        _ = try addBlockedCopy(gate) { _ in finished.append("copy") }
        let file = try sandbox.file("x.txt")
        #expect(await waitUntil { gate.wasAsked })

        let rename = await sandbox.run(.rename(file, to: "y.txt"))

        #expect(rename.failures.isEmpty)
        #expect(finished.values.isEmpty)
        gate.open()
        #expect(await waitUntil { finished.values == ["copy"] })
    }

    @Test func serialPolicyRunsEverythingInOneLine() async throws {
        let serial = try FileOperationSandbox(policy: .serial)
        let file = try serial.file("a.txt")
        serial.queue.add(.duplicate([file]))
        serial.queue.add(.rename(file, to: "b.txt"))

        // 동시에 돌았다면 이름 변경이 먼저 끝나 복제가 실패할 수 있다.
        _ = await serial.run(.newFolder(in: serial.root, name: nil))
        #expect(serial.names() == ["a 복사본.txt", "b.txt", "무제 폴더"])
    }

    // MARK: - 취소

    @Test func cancellingPendingOperationNeverRunsIt() async throws {
        let gate = ConflictGate()
        let cancelled = Recorder<FileOperationOutcome>()
        _ = try addBlockedCopy(gate) { _ in }
        let source = try sandbox.file("b.txt")
        let dest = try sandbox.folder("dest")
        let pending = sandbox.queue.add(.copy([source], to: dest)) { cancelled.append($0.outcome) }

        sandbox.queue.cancel(pending)

        #expect(await waitUntil { cancelled.values == [.cancelled] })
        // 대기 작업의 취소 콜백은 앞 작업이 충돌을 묻기 전에도 올 수 있다.
        try #require(await waitUntil { gate.wasAsked })
        gate.open()
        #expect(await waitUntil { self.sandbox.queue.snapshots.isEmpty })
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    @Test func cancellingWhileWaitingForConflictEndsOperation() async throws {
        let gate = ConflictGate()
        let outcome = Recorder<FileOperationOutcome>()
        let id = try addBlockedCopy(gate) { outcome.append($0.outcome) }
        #expect(await waitUntil { gate.wasAsked })

        sandbox.queue.cancel(id)

        #expect(await waitUntil { outcome.values == [.cancelled] })
        #expect(sandbox.read("blocked/dest/a.txt") == "헌것")
    }

    @Test func cancellingMidCopyLeavesNoPartialFile() async throws {
        let big = try bigFile("src/big.bin")
        try sandbox.file("src/after.txt")
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.allowsCloning = false
        let queue = sandbox.queue
        options.tuning.onDataChunk = { queue.cancelAll() }

        let result = await sandbox.run(.copy([big, sandbox.url("src/after.txt")], to: dest), options: options)

        #expect(result.outcome == .cancelled)
        #expect(result.record.effects.isEmpty)
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    @Test func cancellingMidFolderCopyLeavesNoPartialFolder() async throws {
        _ = try bigFile("src/dir/1.bin", megabytes: 4)
        _ = try bigFile("src/dir/2.bin", megabytes: 4)
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.allowsCloning = false
        let queue = sandbox.queue
        let chunks = Recorder<Int>()
        options.tuning.onDataChunk = {
            chunks.append(1)
            if chunks.values.count == 2 { queue.cancelAll() }
        }

        let result = await sandbox.run(.copy([sandbox.url("src/dir")], to: dest), options: options)

        #expect(result.outcome == .cancelled)
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    // MARK: - 진행률과 일시 정지

    @Test func reportsProgressWithPreflightTotals() async throws {
        try sandbox.file("src/dir/a.txt", "12345")
        try sandbox.file("src/dir/sub/b.txt", "123")
        let dest = try sandbox.folder("dest")
        let seen = Recorder<FileOperationProgress>()
        let observation = sandbox.queue.observe { snapshots in
            snapshots.forEach { seen.append($0.progress) }
        }
        defer { observation.cancel() }

        let result = await sandbox.run(.copy([sandbox.url("src/dir")], to: dest))

        // 폴더 dir, a.txt, 폴더 sub, b.txt
        #expect(result.progress.totalItems == 4)
        #expect(result.progress.completedItems == 4)
        #expect(result.progress.totalBytes == 8)
        #expect(result.progress.completedBytes == 8)
        #expect(result.progress.fractionCompleted == 1)
        #expect(seen.values.allSatisfy { $0.completedItems <= ($0.totalItems ?? Int.max) })
    }

    @Test func pauseAndResumeRunningCopy() async throws {
        let big = try bigFile("src/big.bin", megabytes: 8)
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.allowsCloning = false
        let queue = sandbox.queue
        let paused = Recorder<Bool>()
        options.tuning.onDataChunk = {
            guard paused.values.isEmpty, let id = queue.snapshots.first?.id else { return }
            paused.append(true)
            queue.pause(id)
        }
        let done = Recorder<FileOperationResult>()
        let id = queue.add(.copy([big], to: dest), options: options) { done.append($0) }

        #expect(await waitUntil { queue.snapshots.first?.state == .paused })
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(done.values.isEmpty)

        queue.resume(id)

        #expect(await waitUntil { done.values.count == 1 })
        #expect(done.values.first?.outcome == .completed)
        #expect(FileSystemPrimitives.fileSize(dest.appendingPathComponent("big.bin")) == 8 << 20)
    }

    @Test func completionObserversSeeEveryResult() async throws {
        let seen = Recorder<FileOperationKind>()
        let observation = sandbox.queue.observeCompletions { seen.append($0.operation.kind) }
        defer { observation.cancel() }

        _ = await sandbox.run(.newFolder(in: sandbox.root, name: nil))

        #expect(await waitUntil { seen.values == [.newFolder] })
    }

    @Test func progressTitlesAreKorean() throws {
        let a = URL(fileURLWithPath: "/tmp/a.txt")
        #expect(FileOperation.copy([a], to: URL(fileURLWithPath: "/tmp")).progressTitle == "“a.txt” 복사 중")
        #expect(FileOperation.moveToTrash([a, a, a]).progressTitle == "3개 항목 휴지통으로 이동 중")
    }
}

/// 여러 스레드에서 값을 모은다.
final class Recorder<Value> {
    private let lock = NSLock()
    private var storage: [Value] = []

    func append(_ value: Value) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
