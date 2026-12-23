import Testing
import Foundation
@testable import DachsniffCore

@Suite final class FileOperationSummaryTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    private func paths(_ urls: [URL]) -> [String] {
        urls.map { $0.standardizedFileURL.path }
    }

    // MARK: - 바뀐 폴더

    @Test func copyAndMoveAffectSourceParentsAndDestination() {
        let a = URL(fileURLWithPath: "/x/src/a.txt")
        let b = URL(fileURLWithPath: "/x/other/b.txt")
        let dest = URL(fileURLWithPath: "/x/dest")

        #expect(paths(FileOperation.copy([a, b], to: dest).affectedFolders) == ["/x/src", "/x/other", "/x/dest"])
        #expect(paths(FileOperation.move([a], to: dest).affectedFolders) == ["/x/src", "/x/dest"])
        #expect(paths(FileOperation.newFolder(in: dest, name: nil).affectedFolders) == ["/x/dest"])
        #expect(paths(FileOperation.rename(a, to: "b.txt").affectedFolders) == ["/x/src"])
        #expect(paths(FileOperation.makeAlias([a], in: nil).affectedFolders) == ["/x/src"])
        #expect(paths(FileOperation.makeAlias([a], in: dest).affectedFolders) == ["/x/dest"])
    }

    @Test func undoAffectsTheFoldersOfItsEffects() {
        let record = FileOperationRecord(kind: .move, effects: [
            .moved(from: URL(fileURLWithPath: "/x/src/a.txt"), to: URL(fileURLWithPath: "/x/dest/a.txt")),
            .trashed(original: URL(fileURLWithPath: "/x/dest/old.txt"), trashURL: URL(fileURLWithPath: "/u/.Trash/old.txt")),
        ])
        #expect(paths(FileOperation.revert(record).affectedFolders) == ["/x/src", "/x/dest", "/u/.Trash"])
    }

    @Test func resultMergesOperationAndEffectFoldersWithoutDuplicates() async throws {
        let file = try sandbox.file("src/a.txt")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([file], to: dest))

        #expect(paths(result.affectedFolders) == paths([sandbox.url("src"), dest]))
        #expect(result.affectedFolderKeys == Set(result.affectedFolders.map(FolderKey.of)))
    }

    // MARK: - 실패 요약

    @Test func noSummaryWithoutFailures() async throws {
        let dest = try sandbox.folder("dest")
        let result = await sandbox.run(.newFolder(in: dest, name: nil))
        #expect(result.failureSummary == nil)
    }

    @Test func singleFailureUsesTheEngineMessageAsTitle() async throws {
        let dest = try sandbox.folder("dest")
        let missing = sandbox.url("src/없는.txt")

        let result = await sandbox.run(.copy([missing], to: dest))

        let summary = try #require(result.failureSummary)
        #expect(summary.title == "“없는.txt” 항목을 찾을 수 없습니다.")
        #expect(summary.details.isEmpty)
        #expect(summary.informativeText.isEmpty)
    }

    @Test func manyFailuresAreCountedAndTruncated() async throws {
        let dest = try sandbox.folder("dest")
        let missing = (1...7).map { sandbox.url("src/없음\($0).txt") }

        let result = await sandbox.run(.move(missing, to: dest))

        let summary = try #require(FileOperationFailureSummary(result: result, maximumDetails: 3))
        #expect(summary.title == "“이동” 작업에서 항목 7개를 처리하지 못했습니다.")
        #expect(summary.details == ["“없음1.txt” 항목을 찾을 수 없습니다.",
                                    "“없음2.txt” 항목을 찾을 수 없습니다.",
                                    "“없음3.txt” 항목을 찾을 수 없습니다."])
        #expect(summary.hiddenCount == 4)
        #expect(summary.informativeText.hasSuffix("이 밖에 다른 오류가 4개 더 있습니다."))
    }

    @Test func revertFailuresSayItWasAnUndo() async throws {
        let file = try sandbox.file("src/a.txt")
        let other = try sandbox.file("src/b.txt")
        let dest = try sandbox.folder("dest")
        _ = await sandbox.run(.move([file, other], to: dest))
        // 되돌릴 자리를 둘 다 막는다.
        try sandbox.file("src/a.txt")
        try sandbox.file("src/b.txt")

        let undo = try #require(await sandbox.undo())

        let summary = try #require(undo.failureSummary)
        #expect(summary.title == "“이동” 작업을 되돌리는 중에 항목 2개를 처리하지 못했습니다.")
    }
}
