import Testing
import Foundation
@testable import FinderPlusCore

/// 작업 뒤에 디스크가 바뀐 상태에서의 실행 취소·복귀.
/// 실행 취소는 자기가 만든 것이 아닌 항목을 덮어쓰거나 휴지통으로 보내거나 휴지통에서 꺼내면 안 된다.
@Suite final class FileUndoSafetyTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    private func trashURL(in result: FileOperationResult) throws -> URL {
        for case let .trashed(_, trashURL) in result.record.effects { return trashURL }
        throw FileOperationError(.notFound, url: sandbox.root)
    }

    /// 대소문자만 바꾼 이름 변경(대소문자를 구분하지 않는 볼륨)도 실행 취소·복귀할 수 있다.
    @Test func undoCaseOnlyRename() async throws {
        let file = try sandbox.file("a.txt", "에이")
        _ = await sandbox.run(.rename(file, to: "A.txt"))
        #expect(sandbox.names() == ["A.txt"])

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.isEmpty)
        #expect(sandbox.names() == ["a.txt"])

        let redo = try #require(await sandbox.redo())

        #expect(redo.failures.isEmpty)
        #expect(sandbox.names() == ["A.txt"])
        #expect(sandbox.read("A.txt") == "에이")
    }

    /// 휴지통으로 보낸 항목이 휴지통에서 사라지고 같은 휴지통 이름에 다른 항목이 들어왔다면,
    /// 실행 취소는 그 남의 항목을 꺼내 오지 않는다.
    @Test func undoTrashDoesNotRestoreSomeoneElsesItem() async throws {
        let name = sandbox.uniqueName("mine")
        let file = try sandbox.file(name, "우리 것")
        let trashed = await sandbox.run(.moveToTrash([file]))
        let trashURL = try trashURL(in: trashed)
        // 사용자가 휴지통을 비운 뒤 같은 이름의 다른 항목을 휴지통에 넣었다(다른 프로세스의 것을 덮어쓰지 않게).
        try FileManager.default.removeItem(at: trashURL)
        try Data("남의 것".utf8).write(to: trashURL, options: .withoutOverwriting)
        sandbox.adoptTrashed(trashURL)
        let foreign = try #require(FileItemIdentity(trashURL))

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.map(\.kind) == [.notFound])
        #expect(!sandbox.exists(name))
        #expect(FileItemIdentity(trashURL) == foreign)
    }

    /// 두 폴더의 같은 이름 항목이 차례로 같은 휴지통 이름을 쓴 경우(앞의 것은 휴지통에서 지워졌다).
    /// 앞 작업의 되돌리기가 뒤 작업이 보낸 항목을 제 것으로 알고 꺼내 오면 안 된다.
    @Test func revertDoesNotRestoreItemTrashedByAnotherOperation() async throws {
        let name = sandbox.uniqueName("same")
        let first = try sandbox.file("one/\(name)", "하나")
        let second = try sandbox.file("two/\(name)", "둘")
        let firstTrash = await sandbox.run(.moveToTrash([first]))
        let trashURL = try trashURL(in: firstTrash)
        try FileManager.default.removeItem(at: trashURL)
        let secondTrash = await sandbox.run(.moveToTrash([second]))
        try #require(try self.trashURL(in: secondTrash) == trashURL)

        let revert = await sandbox.run(.revert(firstTrash.record), options: FileOperationOptions(registersUndo: false))

        #expect(revert.failures.map(\.kind) == [.notFound])
        #expect(sandbox.names(in: "one").isEmpty)
        #expect((try? String(contentsOf: trashURL, encoding: .utf8)) == "둘")
    }

    /// 복사본 자리에 사용자가 다른 항목을 놓았다면 실행 취소는 그것을 휴지통으로 보내지 않는다.
    @Test func undoCopyDoesNotTrashItemThatReplacedTheCopy() async throws {
        let source = try sandbox.file("src/a.txt", "원본")
        let dest = try sandbox.folder("dest")
        _ = await sandbox.run(.copy([source], to: dest))
        try FileManager.default.removeItem(at: sandbox.url("dest/a.txt"))
        try sandbox.file("dest/a.txt", "새로 놓은 것")

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.map(\.kind) == [.notFound])
        #expect(sandbox.read("dest/a.txt") == "새로 놓은 것")
    }

    /// 대치한 복사를 실행 취소할 때, 밀려난 항목을 휴지통에서 되돌릴 수 없으면 새 항목도 치우지 않는다
    /// (둘 다 치워 자리가 비는 일이 없게).
    @Test func undoReplaceKeepsNewItemWhenDisplacedItemIsGone() async throws {
        let name = sandbox.uniqueName("a")
        let source = try sandbox.file("src/\(name)", "새것")
        try sandbox.file("dest/\(name)", "헌것")
        let copy = await sandbox.run(
            .copy([source], to: sandbox.url("dest")),
            options: FileOperationOptions(defaultConflictAction: .replace)
        )
        // 사용자가 휴지통을 비웠다.
        try FileManager.default.removeItem(at: try trashURL(in: copy))

        let undo = try #require(await sandbox.undo())

        #expect(!undo.failures.isEmpty)
        #expect(sandbox.read("dest/\(name)") == "새것")
    }

    /// 대치한 이동도 마찬가지: 밀려난 항목이 없으면 옮긴 항목을 되돌리지 않고 둘 다 그대로 둔다.
    @Test func undoReplacingMoveKeepsItemWhenDisplacedItemIsGone() async throws {
        let name = sandbox.uniqueName("a")
        let source = try sandbox.file("src/\(name)", "새것")
        try sandbox.file("dest/\(name)", "헌것")
        let move = await sandbox.run(
            .move([source], to: sandbox.url("dest")),
            options: FileOperationOptions(defaultConflictAction: .replace)
        )
        try FileManager.default.removeItem(at: try trashURL(in: move))

        let undo = try #require(await sandbox.undo())

        #expect(!undo.failures.isEmpty)
        #expect(sandbox.read("dest/\(name)") == "새것")
        #expect(!sandbox.exists("src/\(name)"))
    }

    /// 되돌릴 자리가 차 있으면 실행 취소는 덮어쓰지 않는다(다른 볼륨 이동의 되돌리기 포함).
    @Test func undoCrossVolumeMoveNeverOverwritesOccupiedOrigin() async throws {
        try sandbox.file("src/a.txt", "옮긴 것")
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.forcesCrossVolumeMoves = true
        _ = await sandbox.run(.move([sandbox.url("src/a.txt")], to: dest), options: options)
        try sandbox.file("src/a.txt", "새로 생긴 것")

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.map(\.kind) == [.alreadyExists])
        #expect(sandbox.read("src/a.txt") == "새로 생긴 것")
        #expect(sandbox.read("dest/a.txt") == "옮긴 것")
    }

    /// 실행 취소를 빠르게 여러 번 누르면 되돌리기가 겹쳐 돌지 않고 누른 순서대로 하나씩 돈다.
    /// 겹쳐 돌면 뒤의 되돌리기가 아직 되돌리지 않은 이름을 찾지 못해 실패한다.
    @Test func rapidUndosRunInOrder() async throws {
        var current = try sandbox.file("n0.txt", "내용")
        for index in 1...12 {
            _ = await sandbox.run(.rename(current, to: "n\(index).txt"))
            current = sandbox.url("n\(index).txt")
        }
        let results = Recorder<FileOperationResult>()

        for _ in 1...12 {
            sandbox.queue.undo { results.append($0) }
        }

        #expect(await waitUntil { results.values.count == 12 })
        #expect(results.values.flatMap(\.failures).isEmpty)
        #expect(sandbox.names() == ["n0.txt"])
        #expect(sandbox.undoState().undo == nil)

        let redos = Recorder<FileOperationResult>()
        for _ in 1...12 {
            sandbox.queue.redo { redos.append($0) }
        }

        #expect(await waitUntil { redos.values.count == 12 })
        #expect(redos.values.flatMap(\.failures).isEmpty)
        #expect(sandbox.names() == ["n12.txt"])
    }
}
