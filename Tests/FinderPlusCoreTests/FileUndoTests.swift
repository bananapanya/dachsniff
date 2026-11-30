import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FileUndoTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    // MARK: - 작업별 실행 취소·복귀

    @Test func undoAndRedoCopy() async throws {
        let file = try sandbox.file("a.txt", "에이")
        let dest = try sandbox.folder("dest")
        _ = await sandbox.run(.copy([file], to: dest))
        #expect(sandbox.undoState().undo == "복사 실행 취소")

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.isEmpty)
        #expect(sandbox.names(in: "dest").isEmpty)
        #expect(sandbox.read("a.txt") == "에이")
        #expect(sandbox.undoState() == (nil, "복사 실행 복귀"))

        let redo = try #require(await sandbox.redo())

        #expect(redo.failures.isEmpty)
        #expect(sandbox.read("dest/a.txt") == "에이")
        #expect(redo.resultURLs == [dest.appendingPathComponent("a.txt")])
        #expect(sandbox.undoState() == ("복사 실행 취소", nil))
    }

    @Test func undoAndRedoMove() async throws {
        let file = try sandbox.file("src/a.txt")
        let dest = try sandbox.folder("dest")
        _ = await sandbox.run(.move([file], to: dest))

        let undo = try #require(await sandbox.undo())
        #expect(undo.resultURLs == [file])
        #expect(sandbox.exists("src/a.txt"))
        #expect(!sandbox.exists("dest/a.txt"))
        #expect(sandbox.undoState().redo == "이동 실행 복귀")

        _ = await sandbox.redo()
        #expect(!sandbox.exists("src/a.txt"))
        #expect(sandbox.exists("dest/a.txt"))
    }

    @Test func undoCrossVolumeMove() async throws {
        try sandbox.file("src/dir/a.txt")
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.forcesCrossVolumeMoves = true
        _ = await sandbox.run(.move([sandbox.url("src/dir")], to: dest), options: options)

        _ = await sandbox.undo()

        #expect(sandbox.exists("src/dir/a.txt"))
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    @Test func undoAndRedoRename() async throws {
        let file = try sandbox.file("a.txt")
        _ = await sandbox.run(.rename(file, to: "b.txt"))
        #expect(sandbox.undoState().undo == "이름 변경 실행 취소")

        _ = await sandbox.undo()
        #expect(sandbox.names() == ["a.txt"])

        _ = await sandbox.redo()
        #expect(sandbox.names() == ["b.txt"])
    }

    @Test func undoAndRedoNewFolder() async throws {
        _ = await sandbox.run(.newFolder(in: sandbox.root, name: nil))

        _ = await sandbox.undo()
        #expect(sandbox.names().isEmpty)

        _ = await sandbox.redo()
        #expect(sandbox.names() == ["무제 폴더"])
    }

    @Test func undoRemovesDuplicateAliasAndArchive() async throws {
        let file = try sandbox.file("a.txt")
        _ = await sandbox.run(.duplicate([file]))
        _ = await sandbox.run(.makeAlias([file], in: nil))
        _ = await sandbox.run(.compress([file]))
        #expect(sandbox.names().count == 4)

        #expect(sandbox.undoState().undo == "압축 실행 취소")
        _ = await sandbox.undo()
        #expect(sandbox.undoState().undo == "가상본 만들기 실행 취소")
        _ = await sandbox.undo()
        #expect(sandbox.undoState().undo == "복제 실행 취소")
        _ = await sandbox.undo()
        #expect(sandbox.names() == ["a.txt"])
    }

    @Test func undoAndRedoTrash() async throws {
        try sandbox.file("a.txt", "에이")
        _ = await sandbox.run(.moveToTrash([sandbox.url("a.txt")]))
        #expect(sandbox.undoState().undo == "휴지통으로 이동 실행 취소")

        let undo = try #require(await sandbox.undo())
        #expect(sandbox.read("a.txt") == "에이")
        #expect(undo.resultURLs == [sandbox.url("a.txt")])

        _ = await sandbox.redo()
        #expect(!sandbox.exists("a.txt"))
    }

    /// 밀려난 항목과 새 항목이 휴지통을 오가므로 다른 시험 프로세스와 휴지통 이름이 겹치지 않게 고유 이름을 쓴다.
    @Test func undoReplaceRestoresReplacedItem() async throws {
        let name = sandbox.uniqueName("a")
        let source = try sandbox.file("src/\(name)", "새것")
        try sandbox.file("dest/\(name)", "헌것")
        let copy = await sandbox.run(.copy([source], to: sandbox.url("dest")), options: FileOperationOptions(defaultConflictAction: .replace))
        #expect(copy.failures.isEmpty)
        #expect(sandbox.read("dest/\(name)") == "새것")

        let undo = try #require(await sandbox.undo())
        #expect(undo.failures.isEmpty)
        #expect(sandbox.read("dest/\(name)") == "헌것")

        let redo = try #require(await sandbox.redo())
        #expect(redo.failures.isEmpty)
        #expect(sandbox.read("dest/\(name)") == "새것")
        #expect(sandbox.names(in: "dest") == [name])
    }

    @Test func undoAndRedoMergeMove() async throws {
        try sandbox.file("src/f/new.txt")
        try sandbox.file("dest/f/old.txt")
        _ = await sandbox.run(.move([sandbox.url("src/f")], to: sandbox.url("dest")),
                              options: FileOperationOptions(defaultConflictAction: .merge))
        #expect(!sandbox.exists("src/f"))

        _ = await sandbox.undo()
        #expect(sandbox.names(in: "src/f") == ["new.txt"])
        #expect(sandbox.names(in: "dest/f") == ["old.txt"])

        _ = await sandbox.redo()
        #expect(!sandbox.exists("src/f"))
        #expect(sandbox.names(in: "dest/f") == ["new.txt", "old.txt"])
    }

    // MARK: - 부분 완료

    @Test func undoOfStoppedOperationOnlyUndoesFinishedItems() async throws {
        let first = try sandbox.file("src/1.txt")
        let second = try sandbox.file("src/2.txt", "새것")
        try sandbox.file("dest/2.txt", "헌것")
        let resolver = ScriptedResolver([ConflictResolution(.stop)])
        _ = await sandbox.run(.copy([first, second], to: sandbox.url("dest")),
                              options: FileOperationOptions(conflictResolver: resolver.resolver))

        _ = await sandbox.undo()

        #expect(sandbox.names(in: "dest") == ["2.txt"])
        #expect(sandbox.read("dest/2.txt") == "헌것")
    }

    @Test func failedUndoKeepsRemainderForLater() async throws {
        let a = try sandbox.file("src/a.txt")
        let b = try sandbox.file("src/b.txt")
        let dest = try sandbox.folder("dest")
        _ = await sandbox.run(.move([a, b], to: dest))
        try sandbox.file("src/a.txt", "가로막음")

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.map(\.kind) == [.alreadyExists])
        #expect(sandbox.exists("src/b.txt"))
        #expect(sandbox.exists("dest/a.txt"))
        let remainder = sandbox.callbackQueue.sync { sandbox.queue.undoStack.undoRecordsSnapshot }
        #expect(remainder.last?.effects == [.moved(from: a, to: dest.appendingPathComponent("a.txt"))])
        #expect(sandbox.undoState().redo == "이동 실행 복귀")
    }

    // MARK: - 목록

    @Test func newOperationClearsRedo() async throws {
        let file = try sandbox.file("a.txt")
        _ = await sandbox.run(.rename(file, to: "b.txt"))
        _ = await sandbox.undo()
        #expect(sandbox.undoState().redo != nil)

        _ = await sandbox.run(.newFolder(in: sandbox.root, name: nil))

        #expect(sandbox.undoState() == ("새로운 폴더 실행 취소", nil))
    }

    @Test func stackHonoursLimitAndIgnoresEmptyRecords() {
        let stack = FileUndoStack(limit: 2, callbackQueue: DispatchQueue(label: "undo-test"))
        let url = URL(fileURLWithPath: "/tmp/x")
        stack.register(FileOperationRecord(kind: .copy, effects: []))
        #expect(!stack.canUndo)
        #expect(stack.undoMenuTitle == "실행 취소")

        for kind in [FileOperationKind.copy, .move, .rename] {
            stack.register(FileOperationRecord(kind: kind, effects: [.created(url)]))
        }

        #expect(stack.undoRecordsSnapshot.map(\.kind) == [.move, .rename])
        #expect(stack.undoMenuTitle == "이름 변경 실행 취소")
    }

    @Test func undoWithEmptyStackReturnsNil() async {
        #expect(await sandbox.undo() == nil)
        #expect(await sandbox.redo() == nil)
    }
}
