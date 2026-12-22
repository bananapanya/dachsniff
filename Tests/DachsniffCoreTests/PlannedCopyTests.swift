import Foundation
import Testing
@testable import DachsniffCore

/// 폴더 비교에서 고른 항목을 저마다의 자리로 복사하기(`FileOperation.copyEach`).
@Suite struct PlannedCopyTests {
    private func seen(_ url: URL) throws -> ItemSignature {
        try #require(ItemSignature.now(at: url, checkpoint: {}))
    }

    @Test func oneOperationReachesManyFoldersAndUndoesAtOnce() async throws {
        let sandbox = try FileOperationSandbox()
        let added = try sandbox.file("왼쪽/하위/새 파일", "새 내용")
        let folder = try sandbox.file("왼쪽/폴더/안/깊은 파일", "깊음").deletingLastPathComponent().deletingLastPathComponent()
        let changed = try sandbox.file("왼쪽/바뀜", "왼쪽 내용")
        try sandbox.folder("오른쪽/하위")
        let existing = try sandbox.file("오른쪽/바뀜", "오른쪽")
        let copies = [
            PlannedCopy(source: added, destination: sandbox.url("오른쪽/하위/새 파일")),
            PlannedCopy(source: folder, destination: sandbox.url("오른쪽/폴더")),
            PlannedCopy(source: changed, destination: existing, replacing: try seen(existing)),
        ]
        let resolver = ScriptedResolver([])
        let result = await sandbox.run(.copyEach(copies), options: FileOperationOptions(conflictResolver: resolver.resolver))
        #expect(result.failures.isEmpty)
        #expect(resolver.askedCount == 0)
        #expect(result.resultURLs.map(\.path) == copies.map(\.destination.path))
        #expect(result.progress.completedItems == result.progress.totalItems)
        #expect(sandbox.read("오른쪽/하위/새 파일") == "새 내용")
        #expect(sandbox.read("오른쪽/폴더/안/깊은 파일") == "깊음")
        #expect(sandbox.read("오른쪽/바뀜") == "왼쪽 내용")
        #expect(sandbox.read("왼쪽/바뀜") == "왼쪽 내용")
        #expect(Set(result.operation.affectedFolders.map(\.lastPathComponent)) == ["하위", "오른쪽"])
        #expect(sandbox.undoState().undo == "복사 실행 취소")

        _ = await sandbox.undo()
        #expect(sandbox.names(in: "오른쪽") == ["바뀜", "하위"])
        #expect(sandbox.names(in: "오른쪽/하위").isEmpty)
        #expect(sandbox.read("오른쪽/바뀜") == "오른쪽")
        _ = await sandbox.redo()
        #expect(sandbox.read("오른쪽/바뀜") == "왼쪽 내용")
        #expect(sandbox.exists("오른쪽/폴더/안/깊은 파일"))
    }

    @Test func asksWhenTheDestinationChangedAfterComparing() async throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.file("왼쪽/a", "왼쪽")
        let edited = try sandbox.file("오른쪽/a", "비교할 때")
        let expected = try seen(edited)
        try sandbox.file("오른쪽/a", "비교한 뒤에 고침")
        // 비었던 자리에도 그 사이 파일이 생길 수 있다.
        let other = try sandbox.file("왼쪽/b", "왼쪽")
        try sandbox.file("오른쪽/b", "나중에 생김")
        let resolver = ScriptedResolver([ConflictResolution(.skip), ConflictResolution(.replace)])
        let result = await sandbox.run(.copyEach([
            PlannedCopy(source: source, destination: edited, replacing: expected),
            PlannedCopy(source: other, destination: sandbox.url("오른쪽/b")),
        ]), options: FileOperationOptions(conflictResolver: resolver.resolver))
        #expect(resolver.conflicts.map(\.existing.lastPathComponent) == ["a", "b"])
        #expect(result.failures.isEmpty)
        #expect(result.resultURLs.map(\.lastPathComponent) == ["b"])
        #expect(sandbox.read("오른쪽/a") == "비교한 뒤에 고침")
        #expect(sandbox.read("오른쪽/b") == "왼쪽")
    }

    @Test func fillsInWhenTheReplacedItemIsGone() async throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.file("왼쪽/a", "왼쪽")
        let gone = try sandbox.file("오른쪽/a", "오른쪽")
        let expected = try seen(gone)
        try FileManager.default.removeItem(at: gone)
        let result = await sandbox.run(.copyEach([PlannedCopy(source: source, destination: gone, replacing: expected)]))
        #expect(result.failures.isEmpty)
        #expect(sandbox.read("오른쪽/a") == "왼쪽")
    }

    @Test func replacesAPackageAsAWhole() async throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.file("왼쪽/앱.app/Contents/새것").deletingLastPathComponent().deletingLastPathComponent()
        let existing = try sandbox.file("오른쪽/앱.app/Contents/옛것").deletingLastPathComponent().deletingLastPathComponent()
        let copy = PlannedCopy(source: source, destination: existing, replacing: try seen(existing))
        let result = await sandbox.run(.copyEach([copy]))
        #expect(result.failures.isEmpty)
        #expect(sandbox.names(in: "오른쪽/앱.app/Contents") == ["새것"])

        // 안의 파일이 하나라도 바뀌면 비교할 때의 패키지가 아니다.
        try sandbox.file("오른쪽/앱.app/Contents/사용자가 더함")
        let resolver = ScriptedResolver([ConflictResolution(.skip)])
        let again = await sandbox.run(.copyEach([copy]), options: FileOperationOptions(conflictResolver: resolver.resolver))
        #expect(resolver.askedCount == 1)
        #expect(again.resultURLs.isEmpty)
        #expect(sandbox.exists("오른쪽/앱.app/Contents/사용자가 더함"))
    }

    /// 패키지를 복사하는 사이 앱이 그 안에 저장한 파일은 휴지통이 없는 곳에서도 사라지지 않는다.
    @Test(arguments: [true, false])
    func keepsWhatWasSavedInsideDuringTheCopy(hasTrash: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.file("왼쪽/곡.band/녹음", String(repeating: "새 녹음", count: 1000)).deletingLastPathComponent()
        let existing = try sandbox.file("오른쪽/곡.band/녹음", "옛 녹음").deletingLastPathComponent()
        try sandbox.file("오른쪽/곡.band/메모", "처음")
        let copy = PlannedCopy(source: source, destination: existing, replacing: try seen(existing))
        var options = FileOperationOptions()
        options.tuning.allowsCloning = false
        options.tuning.trashUnavailable = !hasTrash
        options.tuning.onDataChunk = { _ = try? sandbox.file("오른쪽/곡.band/메모", "복사하는 사이 저장함") }
        options.confirmation = { _, reply in reply(true) }
        let result = await sandbox.run(.copyEach([copy]), options: options)
        #expect(result.failures.map(\.kind) == [.itemChanged])
        #expect(result.record.effects.isEmpty)
        #expect(sandbox.read("오른쪽/곡.band/메모") == "복사하는 사이 저장함")
        #expect(sandbox.read("오른쪽/곡.band/녹음") == "옛 녹음")
        #expect(sandbox.leftovers(in: "오른쪽").isEmpty)
    }

    @Test func oneFailureDoesNotStopTheRestAndRetriesAlone() async throws {
        let sandbox = try FileOperationSandbox()
        let first = try sandbox.file("왼쪽/없어진 폴더/a"), second = try sandbox.file("왼쪽/b")
        try sandbox.folder("오른쪽")
        let copies = [
            PlannedCopy(source: first, destination: sandbox.url("오른쪽/없어진 폴더/a")),
            PlannedCopy(source: second, destination: sandbox.url("오른쪽/b")),
        ]
        let result = await sandbox.run(.copyEach(copies))
        #expect(result.failures.map(\.kind) == [.notFound])
        #expect(result.resultURLs.map(\.lastPathComponent) == ["b"])
        let retry = try #require(result.retry)
        #expect(retry.operation == .copyEach([copies[0]]))
        try sandbox.folder("오른쪽/없어진 폴더")
        var options = FileOperationOptions()
        options.retry = retry
        let again = await sandbox.run(retry.operation, options: options)
        #expect(again.failures.isEmpty)
        #expect(sandbox.exists("오른쪽/없어진 폴더/a"))
    }

    @Test func refusesToCopyAFolderIntoItself() async throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.folder("왼쪽/보관")
        try sandbox.folder("왼쪽/보관/백업")
        let result = await sandbox.run(.copyEach([PlannedCopy(source: source, destination: sandbox.url("왼쪽/보관/백업/보관"))]))
        #expect(result.failures.map(\.kind) == [.destinationInsideSource])
        #expect(sandbox.names(in: "왼쪽/보관/백업").isEmpty)
    }

    // MARK: - 휴지통이 없는 위치

    @Test(arguments: [true, false])
    func asksOnceForAllReplacementsWithoutTrash(allowed: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        let copies = try ["a", "b", "c"].map { name in
            let existing = try sandbox.file("오른쪽/\(name)", "기존")
            return PlannedCopy(
                source: try sandbox.file("왼쪽/\(name)", "새 내용"), destination: existing, replacing: try seen(existing))
        }
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions()
        options.tuning.trashUnavailable = true
        options.confirmation = { warning, reply in
            warnings.append(warning)
            reply(allowed)
        }
        let result = await sandbox.run(.copyEach(copies), options: options)
        #expect(warnings.values == [.permanentReplacement(copies.map(\.destination))])
        #expect(warnings.values.first?.title == "기존 항목 3개를 영구 삭제하고 대치할까요?")
        #expect(result.outcome == (allowed ? .completed : .stopped))
        for name in ["a", "b", "c"] { #expect(sandbox.read("오른쪽/\(name)") == (allowed ? "새 내용" : "기존")) }
        #expect(sandbox.leftovers(in: "오른쪽").isEmpty)
    }

    @Test func aChangedItemIsAskedAboutOnItsOwnWithoutTrash() async throws {
        let sandbox = try FileOperationSandbox()
        let first = try sandbox.file("오른쪽/a", "기존"), second = try sandbox.file("오른쪽/b", "기존")
        let copies = [
            PlannedCopy(source: try sandbox.file("왼쪽/a", "새"), destination: first, replacing: try seen(first)),
            PlannedCopy(source: try sandbox.file("왼쪽/b", "새"), destination: second, replacing: try seen(second)),
        ]
        try sandbox.file("오른쪽/b", "비교한 뒤에 고침")
        let resolver = ScriptedResolver([ConflictResolution(.replace)])
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions(conflictResolver: resolver.resolver)
        options.tuning.trashUnavailable = true
        options.confirmation = { warning, reply in
            warnings.append(warning)
            // 고친 파일은 한꺼번에 받은 동의에 들어 있지 않다.
            if case .permanentDeletion = warning { reply(false) } else { reply(true) }
        }
        let result = await sandbox.run(.copyEach(copies), options: options)
        #expect(warnings.values == [.permanentReplacement([first, second]), .permanentDeletion(second)])
        #expect(result.outcome == .stopped)
        #expect(sandbox.read("오른쪽/a") == "새")
        #expect(sandbox.read("오른쪽/b") == "비교한 뒤에 고침")
    }

    /// 한꺼번에 묻는 사이 저장한 파일만 남기고, 나머지는 받은 동의대로 바꾼다.
    @Test func keepsWhatWasSavedWhileAskingAboutAll() async throws {
        let sandbox = try FileOperationSandbox()
        let copies = try ["a", "b", "c"].map { name in
            let existing = try sandbox.file("오른쪽/\(name)", "기존")
            return PlannedCopy(source: try sandbox.file("왼쪽/\(name)", "새 내용"), destination: existing, replacing: try seen(existing))
        }
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions()
        options.tuning.trashUnavailable = true
        options.confirmation = { warning, reply in
            warnings.append(warning)
            do { try sandbox.file("오른쪽/a", "묻는 사이 저장함") } catch { Issue.record(error) }
            reply(true)
        }
        let result = await sandbox.run(.copyEach(copies), options: options)
        #expect(warnings.values.count == 1)
        #expect(result.failures.map(\.kind) == [.itemChanged])
        #expect(sandbox.read("오른쪽/a") == "묻는 사이 저장함")
        #expect(["b", "c"].map { sandbox.read("오른쪽/\($0)") } == ["새 내용", "새 내용"])
        #expect(sandbox.leftovers(in: "오른쪽").isEmpty)
    }

    @Test func checksSpaceForEverythingFirst() async throws {
        let sandbox = try FileOperationSandbox()
        let copies = [
            PlannedCopy(source: try sandbox.file("왼쪽/a", "1234"), destination: sandbox.url("오른쪽/a")),
            PlannedCopy(source: try sandbox.file("왼쪽/하위/b", "567"), destination: sandbox.url("오른쪽/하위/b")),
        ]
        try sandbox.folder("오른쪽/하위")
        let warnings = Recorder<FileOperationWarning>()
        var options = FileOperationOptions()
        options.tuning.availableCapacity = { _ in 5 }
        options.confirmation = { warning, reply in
            warnings.append(warning)
            reply(false)
        }
        let result = await sandbox.run(.copyEach(copies), options: options)
        #expect(result.outcome == .stopped)
        #expect(sandbox.names(in: "오른쪽") == ["하위"])
        guard case .insufficientSpace(_, let required, _)? = warnings.values.first else {
            Issue.record("여유 공간을 묻지 않았다")
            return
        }
        #expect(required == 7)
    }
}
