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
