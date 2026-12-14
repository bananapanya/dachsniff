import Foundation
import Testing
@testable import DachsniffCore

@Suite struct FileRetryAndCutTests {
    private func retry(_ result: FileOperationResult, in sandbox: FileOperationSandbox) async throws -> FileOperationResult {
        let plan = try #require(result.retry)
        var options = FileOperationOptions()
        options.retry = plan
        return await sandbox.run(plan.operation, options: options)
    }

    @Test func partialMoveRetriesOnlyFailuresAndClearsCutOnSuccess() async throws {
        let sandbox = try FileOperationSandbox()
        let good = try sandbox.file("src/ok")
        let bad = try sandbox.file("locked/bad")
        let dest = try sandbox.folder("dest")
        try sandbox.makeReadOnly("locked")
        let files = [good, bad]
        var cut = CutMarker(urls: files, changeCount: 4)
        let started = cut.beginPaste()
        let repeated = cut.beginPaste()
        #expect(started)
        #expect(!repeated)
        #expect(PastePlanner.pendingTransfer(fileURLs: files, cut: cut, changeCount: 4, forceMove: false) == nil)
        let first = await sandbox.run(.move(files, to: dest))
        #expect(first.failures.map(\.url) == [bad])
        #expect(first.completedMoveSources == [good])
        #expect(first.retry?.operation == .move([bad], to: dest))
        var remaining = try #require(cut.finishing(first, changeCount: 4))
        #expect(remaining.contains(bad))
        #expect(!remaining.contains(good))
        #expect(!remaining.isPasting)
        #expect(cut.finishing(first, changeCount: 5) == nil)
        // 이미 옮긴 원본 자리에 다른 파일이 나타나도 다시 붙여넣지 않는다.
        try sandbox.file("src/ok", "다른 파일")
        let pending = PastePlanner.pendingTransfer(fileURLs: files, cut: remaining, changeCount: 4, forceMove: false)
        #expect(pending?.urls == [bad])
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sandbox.url("locked").path)
        let retried = remaining.beginPaste()
        #expect(retried)
        let second = try await retry(first, in: sandbox)
        #expect(second.failures.isEmpty)
        #expect(remaining.finishing(second, changeCount: 4) == nil)
        #expect(sandbox.read("src/ok") == "다른 파일")
        #expect(sandbox.names(in: "dest") == ["bad", "ok"])
    }

    @Test func stoppedOrSkippedMoveKeepsOnlyUnfinishedCutItems() async throws {
        let sandbox = try FileOperationSandbox()
        let a = try sandbox.file("src/a")
        let b = try sandbox.file("src/b")
        let c = try sandbox.file("src/c")
        try sandbox.file("dest/b")
        try sandbox.file("dest/c")
        var marker = CutMarker(urls: [a, b, c], changeCount: 7)
        let started = marker.beginPaste()
        #expect(started)
        let resolver = ScriptedResolver([ConflictResolution(.skip), ConflictResolution(.stop)])
        let result = await sandbox.run(.move([a, b, c], to: sandbox.url("dest")),
                                       options: FileOperationOptions(conflictResolver: resolver.resolver))
        let remaining = try #require(marker.finishing(result, changeCount: 7))
        #expect(remaining.paths == CutMarker(urls: [b, c], changeCount: 7).paths)
        #expect(result.retry == nil)
    }

    @Test func cancelledCutCanPasteAgain() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("src/a")
        try sandbox.file("dest/a")
        let gate = ConflictGate()
        let finished = Recorder<FileOperationResult>()
        var marker = CutMarker(urls: [file], changeCount: 1)
        let started = marker.beginPaste()
        #expect(started)
        let id = sandbox.queue.add(.move([file], to: sandbox.url("dest")),
                                   options: FileOperationOptions(conflictResolver: gate.resolver)) { finished.append($0) }
        try #require(await waitUntil { gate.wasAsked })
        sandbox.queue.cancel(id)
        try #require(await waitUntil { !finished.values.isEmpty })
        let result = try #require(finished.values.first)
        #expect(result.outcome == .cancelled)
        let remaining = marker.finishing(result, changeCount: 1)
        let pending = PastePlanner.pendingTransfer(fileURLs: [file], cut: remaining, changeCount: 1, forceMove: false)
        #expect(pending == PendingTransfer(urls: [file], intent: .move))
    }

    @Test func retrySkipsSuccessfulFilesAndNewChildrenInMergedFolders() async throws {
        let sandbox = try FileOperationSandbox()
        try sandbox.file("src/f/nested/a", "하나")
        try sandbox.file("src/f/ok", "둘")
        let locked = try sandbox.readOnlyFolder("dest/f/nested")
        let first = await sandbox.run(.copy([sandbox.url("src/f")], to: sandbox.url("dest")),
                                      options: FileOperationOptions(defaultConflictAction: .merge))
        try #require(first.failures.count == 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        try sandbox.file("src/f/nested/later")
        try sandbox.file("dest/f/ok", "새 내용")
        let second = try await retry(first, in: sandbox)
        #expect(second.failures.isEmpty)
        #expect(sandbox.names(in: "dest") == ["f"])
        #expect(sandbox.names(in: "dest/f") == ["nested", "ok"])
        #expect(sandbox.read("dest/f/ok") == "새 내용")
        #expect(sandbox.names(in: "dest/f/nested") == ["a"])
    }

    @Test func retryRefusesAnotherSourceAtTheSamePath() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("a", "처음")
        let first = await sandbox.run(.move([file], to: sandbox.url("absent")))
        try FileManager.default.moveItem(at: file, to: sandbox.url("saved"))
        try sandbox.file("a", "교체됨")
        try sandbox.folder("absent")
        let second = try await retry(first, in: sandbox)
        #expect(second.failures.map(\.kind) == [.itemChanged])
        #expect(sandbox.read("a") == "교체됨")
        #expect(sandbox.names(in: "absent").isEmpty)
    }

    @Test func failedUndoCanOnlyRetryItsOwnRemainder() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("a")
        _ = await sandbox.run(.rename(file, to: "b"))
        try sandbox.file("a", "기존")
        let first = try #require(await sandbox.undo())
        #expect(first.canRetryRevert(on: sandbox.queue.undoStack, redo: false))
        #expect(!first.canRetryRevert(on: sandbox.queue.undoStack, redo: true))
        _ = await sandbox.run(.newFolder(in: sandbox.root, name: "다른 작업"))
        #expect(!first.canRetryRevert(on: sandbox.queue.undoStack, redo: false))
    }
}
