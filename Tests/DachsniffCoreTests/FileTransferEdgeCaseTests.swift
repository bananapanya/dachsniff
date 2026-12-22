import Testing
import Foundation
@testable import DachsniffCore

/// 심볼릭 링크, 병합, 충돌 해결자, 이름 길이 한도처럼 사용자 항목을 엉뚱하게 건드리기 쉬운 경우.
@Suite final class FileTransferEdgeCaseTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    // MARK: - 폴더와 그 안의 항목을 함께 고름

    /// 펼친 목록에서 모두 고른 것처럼 `폴더`, 그 안의 항목, 이름이 비슷한 다른 폴더의 항목을 넘긴다.
    private func nestedSelection() throws -> [URL] {
        try sandbox.file("폴더/안.txt", "안")
        try sandbox.file("폴더/더 안/깊은.txt", "깊은")
        try sandbox.file("폴더 2/밖.txt", "밖")
        return ["폴더", "폴더/안.txt", "폴더/더 안", "폴더/더 안/깊은.txt", "폴더 2/밖.txt"].map(sandbox.url)
    }

    @Test(arguments: [TransferIntent.copy, .move]) func nestedItemsFollowTheirFolder(intent: TransferIntent) async throws {
        let sources = try nestedSelection()
        let destination = try sandbox.folder("대상")

        let result = await sandbox.run(.transfer(sources.reversed(), into: destination, intent: intent))

        #expect(result.failures.isEmpty)
        #expect(sandbox.names(in: "대상") == ["밖.txt", "폴더"])
        #expect(sandbox.names(in: "대상/폴더") == ["더 안", "안.txt"])
        #expect(sandbox.exists("폴더") == (intent == .copy))
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(sandbox.read("폴더/더 안/깊은.txt") == "깊은")
        #expect(sandbox.names(in: "대상").isEmpty)
    }

    @Test func nestedItemsGoToTrashWithTheirFolder() async throws {
        let result = await sandbox.run(.moveToTrash(try nestedSelection()))

        #expect(result.failures.isEmpty)
        #expect(result.record.effects.count == 2)
        #expect(!sandbox.exists("폴더") && sandbox.names(in: "폴더 2").isEmpty)
    }

    /// 링크를 복사하면 링크만 간다. 링크를 펼쳐 함께 고른 안쪽 항목은 따로 복사한다.
    @Test func itemsBehindAChosenLinkAreKept() async throws {
        try sandbox.file("원본/안.txt", "안")
        try FileManager.default.createSymbolicLink(at: sandbox.url("링크"), withDestinationURL: sandbox.url("원본"))
        let destination = try sandbox.folder("대상")

        let result = await sandbox.run(.copy([sandbox.url("링크"), sandbox.url("링크/안.txt")], to: destination))

        #expect(result.failures.isEmpty)
        #expect(sandbox.names(in: "대상") == ["링크", "안.txt"])
    }

    // MARK: - 심볼릭 링크

    /// 병합은 심볼릭 링크를 따라 들어가지 않는다. 링크가 가리키는 폴더는 그대로다.
    @Test func mergeNeverFollowsSymlinks() async throws {
        try sandbox.file("outside/own.txt", "밖")
        try sandbox.folder("src/f")
        try FileManager.default.createSymbolicLink(at: sandbox.url("src/f/link"), withDestinationURL: sandbox.url("outside"))
        try sandbox.file("dest/f/link/keep.txt", "안")

        let result = await sandbox.run(
            .copy([sandbox.url("src/f")], to: sandbox.url("dest")),
            options: FileOperationOptions(defaultConflictAction: .merge)
        )

        #expect(result.failures.isEmpty)
        #expect(sandbox.names(in: "dest/f/link") == ["keep.txt"])
        #expect(sandbox.names(in: "outside") == ["own.txt"])
        let copiedLink = sandbox.url("dest/f/link 2")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: copiedLink.path) == sandbox.url("outside").path)
    }

    /// 링크를 휴지통으로 보내거나 다른 볼륨으로 옮겨도(복사 후 삭제) 가리키는 대상은 지우지 않는다.
    @Test func trashingOrMovingSymlinkNeverTouchesTarget() async throws {
        try sandbox.file("target/own.txt", "대상")
        try sandbox.folder("src")
        try FileManager.default.createSymbolicLink(at: sandbox.url("src/link"), withDestinationURL: sandbox.url("target"))
        try FileManager.default.createSymbolicLink(at: sandbox.url("trash-me"), withDestinationURL: sandbox.url("target"))
        let dest = try sandbox.folder("dest")

        let moved = await sandbox.run(.move([sandbox.url("src/link")], to: dest), options: .crossVolume)
        let trashed = await sandbox.run(.moveToTrash([sandbox.url("trash-me")]))

        #expect(moved.failures.isEmpty)
        #expect(trashed.failures.isEmpty)
        #expect(sandbox.read("target/own.txt") == "대상")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: sandbox.url("dest/link").path) == sandbox.url("target").path)
    }

    /// 대상 폴더가 원본이 있는 폴더를 가리키는 심볼릭 링크면, 같은 폴더로 옮기거나 복사하는 것이다.
    /// 원본이 자기 자신과 충돌해 "대치"로 원본을 휴지통에 보내면 안 된다.
    @Test func transferIntoSymlinkToOwnFolderTreatsItAsSameFolder() async throws {
        let file = try sandbox.file("src/a.txt", "원본")
        try FileManager.default.createSymbolicLink(at: sandbox.url("alias"), withDestinationURL: sandbox.url("src"))
        let replace = FileOperationOptions(defaultConflictAction: .replace)

        let move = await sandbox.run(.move([file], to: sandbox.url("alias")), options: replace)
        let copy = await sandbox.run(.copy([file], to: sandbox.url("alias")), options: replace)

        #expect(move.failures.isEmpty)
        #expect(move.record.effects.isEmpty)
        #expect(copy.failures.isEmpty)
        #expect(sandbox.names(in: "src") == ["a 복사본.txt", "a.txt"])
        #expect(sandbox.read("src/a.txt") == "원본")
        #expect(!copy.record.effects.contains { if case .trashed = $0 { return true } else { return false } })
    }

    // MARK: - 병합

    /// 병합 안에서 파일이 같은 이름의 폴더를 대치해도 실행 취소로 둘 다 돌아온다.
    @Test func mergeReplacingFolderWithFileIsUndoable() async throws {
        try sandbox.file("src/f/x", "파일")
        try sandbox.file("dest/f/x/inner.txt", "폴더 안")
        let resolver = ScriptedResolver([ConflictResolution(.merge), ConflictResolution(.replace)])

        let result = await sandbox.run(
            .move([sandbox.url("src/f")], to: sandbox.url("dest")),
            options: FileOperationOptions(conflictResolver: resolver.resolver)
        )

        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/f/x") == "파일")
        #expect(!sandbox.exists("src/f"))

        let undo = try #require(await sandbox.undo())

        #expect(undo.failures.isEmpty)
        #expect(sandbox.read("src/f/x") == "파일")
        #expect(sandbox.read("dest/f/x/inner.txt") == "폴더 안")
    }

    // MARK: - 충돌 해결자

    /// 해결자가 같은 질문에 두 번 답해도 첫 답만 쓰고, 두 번째 답이 다음 질문의 답이 되지 않는다.
    @Test func resolverAnsweringTwiceUsesFirstAnswerOnly() async throws {
        for name in ["a", "b"] {
            try sandbox.file("src/\(name).txt", "새것")
            try sandbox.file("dest/\(name).txt", "헌것")
        }
        let asked = Recorder<FileConflict>()
        let resolver: FileConflictResolver = { conflict, reply in
            asked.append(conflict)
            reply(ConflictResolution(.keepBoth))
            reply(ConflictResolution(.replace))
        }

        let result = await sandbox.run(
            .copy([sandbox.url("src/a.txt"), sandbox.url("src/b.txt")], to: sandbox.url("dest")),
            options: FileOperationOptions(conflictResolver: resolver)
        )

        #expect(asked.values.count == 2)
        #expect(result.failures.isEmpty)
        #expect(sandbox.names(in: "dest") == ["a 2.txt", "a.txt", "b 2.txt", "b.txt"])
        #expect(sandbox.read("dest/a.txt") == "헌것")
        #expect(sandbox.read("dest/b.txt") == "헌것")
    }

    // MARK: - 긴 이름

    /// 이름 길이 한도는 분해(NFD)한 UTF-16 255단위다(APFS·HFS+). 한도에 가까운 이름(국기 이모지 63개 = 252단위)도
    /// 복사할 수 있어야 한다. 임시 이름이 원래 이름 앞부분을 글자 수로만 잘라 한도를 넘으면 안 된다.
    @Test func copiesItemWithNameNearTheLimit() async throws {
        let name = String(repeating: "🇰🇷", count: 63)
        #expect(FinderNaming.fileSystemLength(name) == 252)
        try sandbox.file("src/\(name)", "긴 이름")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([sandbox.url("src/\(name)")], to: dest))

        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/\(name)") == "긴 이름")
    }

    /// 한도까지 찬 이름을 복제하면 " 복사본"을 붙일 자리를 위해 이름 본체를 줄인다.
    @Test func duplicatesItemWhoseNameIsAtTheLimit() async throws {
        let name = String(repeating: "a", count: 251) + ".txt"
        let file = try sandbox.file(name, "원본")

        let result = await sandbox.run(.duplicate([file]))

        #expect(result.failures.isEmpty)
        let copy = try #require(result.resultURLs.first)
        #expect(FinderNaming.fileSystemLength(copy.lastPathComponent) <= 255)
        #expect(copy.lastPathComponent.hasSuffix(" 복사본.txt"))
        #expect(sandbox.read(copy.lastPathComponent) == "원본")
        #expect(sandbox.read(name) == "원본")
    }

    /// 한도까지 찬 이름끼리 겹쳐 "둘 다 유지"를 고르면 번호를 붙일 자리를 만든다.
    @Test func keepBothWorksForNameAtTheLimit() async throws {
        let name = String(repeating: "가", count: 125) + ".txt"  // NFD로 254단위
        try sandbox.file("src/\(name)", "새것")
        try sandbox.file("dest/\(name)", "헌것")

        let result = await sandbox.run(.copy([sandbox.url("src/\(name)")], to: sandbox.url("dest")))

        #expect(result.failures.isEmpty)
        #expect(sandbox.names(in: "dest").count == 2)
        #expect(sandbox.read("dest/\(name)") == "헌것")
    }
}
