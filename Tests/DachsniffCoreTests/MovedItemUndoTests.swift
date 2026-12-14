import Foundation
import Testing
@testable import DachsniffCore

@Suite struct MovedItemUndoTests {
    // 원본을 보관한 채 다른 항목을 놓는다. 같은 이름이라도 서로 다른 inode임을 보장한다.
    @Test(arguments: [false, true])
    func undoRejectsReplacementAndKeepsIdentityForRetry(rename: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        let original = try sandbox.file("src/a.txt", "처음")
        let folder = try sandbox.folder("dest")
        let operation: FileOperation = rename ? .rename(original, to: "b.txt") : .move([original], to: folder)
        let path = rename ? "src/b.txt" : "dest/a.txt"
        let moved = sandbox.url(path)
        let result = await sandbox.run(operation)
        try #require(result.failures.isEmpty)
        try FileManager.default.moveItem(at: moved, to: sandbox.url("saved.txt"))
        try sandbox.file(path, "다른 파일")

        for _ in 0..<2 {
            let undo = try #require(await sandbox.undo())
            #expect(undo.failures.map(\.kind) == [.itemChanged])
            #expect(undo.record.effects.isEmpty)
            #expect(!sandbox.exists("src/a.txt"))
            #expect(sandbox.read(path) == "다른 파일")
            #expect(!sandbox.queue.undoStack.canRedo)
        }
        try FileManager.default.moveItem(at: moved, to: sandbox.url("other.txt"))
        try FileManager.default.moveItem(at: sandbox.url("saved.txt"), to: moved)
        let retry = try #require(await sandbox.undo())
        #expect(retry.failures.isEmpty)
        #expect(sandbox.read("src/a.txt") == "처음")
    }

    @Test func redoRejectsReplacement() async throws {
        let sandbox = try FileOperationSandbox()
        let original = try sandbox.file("a", "원본")
        _ = await sandbox.run(.rename(original, to: "b"))
        _ = await sandbox.undo()
        try FileManager.default.moveItem(at: original, to: sandbox.url("saved"))
        try sandbox.file("a", "다른 파일")
        let redo = try #require(await sandbox.redo())
        #expect(redo.failures.count == 1)
        #expect(sandbox.read("a") == "다른 파일")
        #expect(!sandbox.exists("b"))
    }

    @Test func samePathsInTwoOperationsDoNotShareIdentity() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("a", "첫째")
        _ = await sandbox.run(.rename(file, to: "b"))
        try FileManager.default.moveItem(at: sandbox.url("b"), to: sandbox.url("saved"))
        try sandbox.file("a", "둘째")
        _ = await sandbox.run(.rename(file, to: "b"))
        _ = await sandbox.undo()
        try FileManager.default.moveItem(at: file, to: sandbox.url("b"))
        let undo = try #require(await sandbox.undo())
        #expect(undo.failures.count == 1)
        #expect(sandbox.read("b") == "둘째")
        #expect(!sandbox.exists("a"))
    }
}
