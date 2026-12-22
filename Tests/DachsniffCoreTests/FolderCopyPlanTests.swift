import Foundation
import Testing
@testable import DachsniffCore

/// 비교 결과에서 고른 줄을 복사하고, 끝난 작업을 결과에 반영하기.
@Suite struct FolderCopyPlanTests {
    /// 비교한 뒤 생긴 폴더와 합치면서 건너뛴 파일이 있으면 복사했다고 하지 않는다.
    @Test func onlyWholeCopiesCountAsCopied() async throws {
        let compare = try FolderCompareSandbox()
        let sandbox = try FileOperationSandbox()
        for path in ["폴더/a", "폴더/b", "둘 다", "건너뜀", "새 파일", "새 폴더/c"] { try compare.file(.left, path) }
        try compare.file(.left, "바꿈", "길어진 내용", later: 60)
        try compare.file(.right, "바꿈")
        let comparison = try compare.compare()
        func plan(_ names: String...) -> FolderCopyPlan {
            comparison.copyPlan(to: .right, rows: comparison.rows.filter { names.contains($0.path) })
        }
        func copied(_ outcome: FolderCopyPlan.Outcome) -> Set<String> {
            Set(comparison.rows.filter { outcome.copiedRowIDs.contains($0.id) }.map(\.path))
        }
        for path in ["폴더/a", "둘 다", "건너뜀"] { try compare.file(.right, path, "비교한 뒤에 생김") }

        let whole = plan("새 파일", "새 폴더", "바꿈")
        let wholeOutcome = whole.outcome(of: await sandbox.run(.copyEach(whole.copies)))
        #expect(copied(wholeOutcome) == ["새 파일", "새 폴더", "바꿈"])
        #expect(!wholeOutcome.isOutdated)

        let skipped = plan("건너뜀")
        let skipping = FileOperationOptions(conflictResolver: ScriptedResolver([ConflictResolution(.skip)]).resolver)
        let skippedOutcome = skipped.outcome(of: await sandbox.run(.copyEach(skipped.copies), options: skipping))
        #expect(skippedOutcome == .init(copiedRowIDs: [], isOutdated: false))

        for (name, answers) in [("폴더", [ConflictAction.merge, .skip]), ("둘 다", [.keepBoth])] {
            let part = plan(name), resolver = ScriptedResolver(answers.map { ConflictResolution($0) })
            let result = await sandbox.run(.copyEach(part.copies), options: FileOperationOptions(conflictResolver: resolver.resolver))
            #expect(result.failures.isEmpty)
            #expect(resolver.askedCount == answers.count)
            #expect(part.outcome(of: result) == .init(copiedRowIDs: [], isOutdated: true))
        }
        #expect(try String(contentsOf: compare.url(.right, "폴더/a"), encoding: .utf8) == "비교한 뒤에 생김")
        #expect(FileSystemPrimitives.exists(compare.url(.right, "폴더/b")))
    }

    @Test func copyingTheDefaultRowsMakesTheFoldersMatch() async throws {
        let compare = try FolderCompareSandbox()
        let sandbox = try FileOperationSandbox()
        try compare.file(.left, "새 폴더/안/a")
        try compare.file(.left, "하위/새 파일")
        try compare.folder(.right, "하위")
        try compare.file(.left, "왼쪽이 최신", "왼쪽 내용", later: 60)
        try compare.file(.right, "왼쪽이 최신", "옛 내용입니다")
        try compare.file(.left, "오른쪽이 최신", "옛 내용입니다")
        try compare.file(.right, "오른쪽이 최신", "오른쪽 내용", later: 60)
        try compare.file(.right, "오른쪽에만")
        let comparison = try compare.compare()
        let defaults = comparison.copyPlan(to: .right, rows: comparison.rows.filter { $0.isCopiedByDefault(to: .right) })
        #expect(Set(defaults.copies.map(\.source.lastPathComponent)) == ["새 폴더", "새 파일", "왼쪽이 최신"])
        #expect(defaults.replacementCount == 1)
        #expect(defaults.newerReplacementCount == 0)
        let result = await sandbox.run(.copyEach(defaults.copies))
        #expect(result.failures.isEmpty)
        #expect(try compare.compare().lines == ["오른쪽에만 오른쪽에만 있음", "오른쪽이 최신 다름 · 오른쪽이 최신"])

        // 직접 고르면 더 최신인 것도 대치할 수 있고, 그때는 그렇다고 알린다.
        let all = comparison.copyPlan(to: .right, rows: comparison.rows)
        #expect(all.copies.count == 4)
        #expect(all.newerReplacementCount == 1)
        #expect(FolderCompareText.confirmation(all)?.details.contains("그중 1개는 지금 오른쪽에 있는 것이 더 최신입니다.") == true)
        #expect(FolderCompareText.confirmation(comparison.copyPlan(to: .left, rows: comparison.rows.filter { $0.path == "오른쪽에만" })) == nil)
    }
}
