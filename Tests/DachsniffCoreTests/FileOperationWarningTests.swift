import Foundation
import Testing
@testable import DachsniffCore

@Suite struct FileOperationWarningTests {
    @Test(arguments: [false, true])
    func noImplicitPermanentDeletion(moving: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.file("src/a", "새 파일")
        let dest = try sandbox.folder("dest")
        try sandbox.file("dest/a", "기존")
        var options = FileOperationOptions(defaultConflictAction: .replace)
        options.tuning.trashUnavailable = true
        let operation: FileOperation = moving ? .move([source], to: dest) : .copy([source], to: dest)
        let result = await sandbox.run(operation, options: options)
        #expect(result.outcome == .stopped)
        #expect(result.record.effects.isEmpty)
        #expect(sandbox.read("src/a") == "새 파일")
        #expect(sandbox.read("dest/a") == "기존")
        #expect(sandbox.leftovers(in: "dest").isEmpty)
    }

    @Test func applyToAllDoesNotConfirmPermanentDeletion() async throws {
        let sandbox = try FileOperationSandbox()
        let a = try sandbox.file("src/a", "새 파일")
        let b = try sandbox.file("src/b", "새 파일")
        let oldA = try sandbox.file("dest/a", "기존")
        let oldB = try sandbox.file("dest/b", "기존")
        let resolver = ScriptedResolver([ConflictResolution(.replace, applyToAll: true)])
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions(conflictResolver: resolver.resolver)
        options.tuning.trashUnavailable = true
        options.confirmation = { warning, reply in
            warnings.append(warning)
            reply(warning == .permanentDeletion(oldA))
        }
        let result = await sandbox.run(.move([a, b], to: sandbox.url("dest")), options: options)
        #expect(resolver.askedCount == 1)
        #expect(warnings.values == [.permanentDeletion(oldA), .permanentDeletion(oldB)])
        #expect(result.outcome == .stopped)
        #expect(result.record.effects.contains(.deletedPermanently(oldA)))
        #expect(sandbox.read("dest/a") == "새 파일")
        #expect(sandbox.read("dest/b") == "기존")
        #expect(sandbox.read("src/b") == "새 파일")
        #expect(sandbox.leftovers(in: "dest").isEmpty)
    }

    @Test func changedItemIsNotDeletedAfterPrompt() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("src/a")
        let old = try sandbox.file("dest/a")
        var options = FileOperationOptions(defaultConflictAction: .replace)
        options.tuning.trashUnavailable = true
        options.confirmation = { _, reply in
            do {
                try FileManager.default.moveItem(at: old, to: sandbox.url("saved"))
                try sandbox.file("dest/a", "교체됨")
            } catch { Issue.record(error) }
            reply(true)
        }
        let result = await sandbox.run(.copy([file], to: sandbox.url("dest")), options: options)
        #expect(result.failures.count == 1)
        #expect(sandbox.read("dest/a") == "교체됨")
        #expect(sandbox.leftovers(in: "dest").isEmpty)
    }

    /// 묻는 사이 같은 파일에 그대로 덮어쓴 내용도 지우지 않는다. 폴더면 안의 파일까지 본다.
    @Test(arguments: ["a", "폴더/안/a"], [false, true])
    func itemSavedInPlaceWhileAskingIsNotDeleted(path: String, moving: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        let name = String(path.split(separator: "/")[0])
        try sandbox.file("src/\(path)", "새 파일")
        let old = try sandbox.file("dest/\(path)", "기존")
        var options = FileOperationOptions(defaultConflictAction: .replace)
        options.tuning.trashUnavailable = true
        options.confirmation = { _, reply in
            let before = FileItemIdentity(old)
            do { try sandbox.file("dest/\(path)", "저장") } catch { Issue.record(error) }
            #expect(FileItemIdentity(old) == before)
            reply(true)
        }
        let operation: FileOperation = moving
            ? .move([sandbox.url("src/\(name)")], to: sandbox.url("dest")) : .copy([sandbox.url("src/\(name)")], to: sandbox.url("dest"))
        let result = await sandbox.run(operation, options: options)
        #expect(result.failures.map(\.kind) == [.itemChanged])
        #expect(result.record.effects.isEmpty)
        #expect(sandbox.read("dest/\(path)") == "저장")
        #expect(sandbox.read("src/\(path)") == "새 파일")
        #expect(sandbox.leftovers(in: "dest").isEmpty)
    }

    // MARK: - 휴지통이 없는 위치에서 지우기

    @Test func asksOnceBeforeDeletingWhereThereIsNoTrash() async throws {
        let sandbox = try FileOperationSandbox()
        let urls = [try sandbox.file("a"), try sandbox.file("폴더/b").deletingLastPathComponent(), try sandbox.file("c")]
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions()
        options.tuning.trashUnavailable = true
        options.confirmation = { warning, reply in
            #expect(sandbox.names() == ["a", "c", "폴더"])
            warnings.append(warning)
            reply(true)
        }
        let result = await sandbox.run(.moveToTrash(urls), options: options)
        #expect(warnings.values == [.deletionWithoutTrash(urls)])
        #expect(result.failures.isEmpty)
        #expect(result.record.effects == urls.map(FileEffect.deletedPermanently))
        #expect(!result.record.isUndoable)
        #expect(result.progress.completedItems == 3)
        #expect(sandbox.names().isEmpty)
    }

    @Test func decliningKeepsEverythingAndNoAnswerFails() async throws {
        let sandbox = try FileOperationSandbox()
        let urls = [try sandbox.file("a"), try sandbox.file("b")]
        var options = FileOperationOptions()
        options.tuning.trashUnavailable = true
        // 물을 수 없으면 지우지 않고 이유를 알린다.
        let silent = await sandbox.run(.moveToTrash(urls), options: options)
        #expect(silent.failures.map(\.kind) == [.trashUnavailable, .trashUnavailable])
        options.confirmation = { _, reply in reply(false) }
        let declined = await sandbox.run(.moveToTrash(urls), options: options)
        #expect(declined.outcome == .stopped)
        #expect(declined.record.effects.isEmpty)
        #expect(sandbox.names() == ["a", "b"])
    }

    @Test func itemReplacedWhileAskingIsNotDeleted() async throws {
        let sandbox = try FileOperationSandbox()
        let changed = try sandbox.file("a"), same = try sandbox.file("b")
        var options = FileOperationOptions()
        options.tuning.trashUnavailable = true
        options.confirmation = { _, reply in
            do {
                try FileManager.default.moveItem(at: changed, to: sandbox.url("saved"))
                try sandbox.file("a", "교체됨")
            } catch { Issue.record(error) }
            reply(true)
        }
        let result = await sandbox.run(.moveToTrash([changed, same]), options: options)
        #expect(result.failures.map(\.kind) == [.itemChanged])
        #expect(sandbox.read("a") == "교체됨")
        #expect(sandbox.names() == ["a", "saved"])
    }

    // MARK: - 여유 공간

    @Test func checksTotalBeforeAnyWriteAndHonorsStop() async throws {
        let sandbox = try FileOperationSandbox()
        let first = try sandbox.file("src/a", "123")
        try sandbox.file("src/f/b", "4567")
        let dest = try sandbox.folder("dest")
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions.crossVolume
        options.tuning.availableCapacity = { _ in 4 }
        options.confirmation = { warning, reply in
            #expect(sandbox.names(in: "dest").isEmpty)
            warnings.append(warning)
            reply(false)
        }
        let result = await sandbox.run(.move([first, sandbox.url("src/f")], to: dest), options: options)
        #expect(result.outcome == .stopped)
        #expect(result.record.effects.isEmpty)
        #expect(warnings.values == [.insufficientSpace(folder: dest.resolvingSymlinksInPath(), required: 7, available: 4)])
        #expect(warnings.values.first?.details.contains("부족한 공간") == true)
        #expect(sandbox.names(in: "src") == ["a", "f"])
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    @Test func unknownCapacityAndInstantMoveDoNotBlock() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("src/a")
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.availableCapacity = { _ in nil }
        let copy = await sandbox.run(.copy([file], to: dest), options: options)
        #expect(copy.failures.isEmpty)
        options.tuning.availableCapacity = { _ in 0 }
        let move = await sandbox.run(.move([file], to: sandbox.root), options: options)
        #expect(move.failures.isEmpty)
        #expect(sandbox.exists("a"))
    }

    @Test func duplicateAndArchiveAlsoCheckSpace() async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("a", "1234")
        var options = FileOperationOptions()
        options.tuning.availableCapacity = { _ in 1 }
        for operation in [FileOperation.duplicate([file]), .compress([file])] {
            let failure = await sandbox.run(operation, options: options)
            #expect(failure.failures.map(\.kind) == [.diskFull])
            #expect(sandbox.names() == ["a"])
        }
        options.confirmation = { _, reply in reply(true) }
        let copy = await sandbox.run(.duplicate([file]), options: options)
        #expect(copy.failures.isEmpty)
        #expect(sandbox.names().count == 2)
    }
}
