import Testing
import Foundation
@testable import FinderPlusCore

/// 복사·이동이 실패하거나 중간에 끊겨도 사용자 항목을 잃거나 숨기지 않는지.
/// 실패하면 두 항목을 그대로 두고 항목별 오류를 남기는 것이 안전한 동작이다.
@Suite final class FileTransferSafetyTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    // MARK: - 대치

    /// 원본을 옮길 수 없는데(원본 폴더 쓰기 금지) 기존 항목만 휴지통으로 가 버리면 안 된다.
    @Test func sameVolumeMoveReplaceKeepsExistingWhenSourceCannotMove() async throws {
        let source = try sandbox.file("src/a.txt", "새것")
        try sandbox.file("dest/a.txt", "헌것")
        try sandbox.makeReadOnly("src")

        let result = await sandbox.run(
            .move([source], to: sandbox.url("dest")),
            options: FileOperationOptions(defaultConflictAction: .replace)
        )

        #expect(result.failures.map(\.kind) == [.permissionDenied])
        #expect(sandbox.read("dest/a.txt") == "헌것")
        #expect(sandbox.read("src/a.txt") == "새것")
        #expect(result.record.effects.isEmpty)
        #expect(sandbox.names(in: "dest") == ["a.txt"])
    }

    /// 대치하려던 기존 항목을 치우지 못하면(잠김) 만들어 둔 임시 사본을 남김없이 지운다.
    /// 사본 안에 잠긴 파일과 쓰기 금지 폴더가 있어도 마찬가지다.
    @Test func failedReplaceLeavesNoHiddenTemporaryCopy() async throws {
        try sandbox.file("src/x/locked.txt", "잠김")
        try sandbox.file("src/x/ro/inner.txt", "안")
        try sandbox.lock("src/x/locked.txt")
        try sandbox.makeReadOnly("src/x/ro")
        try sandbox.file("dest/x", "헌것")
        try sandbox.lock("dest/x")

        let result = await sandbox.run(
            .copy([sandbox.url("src/x")], to: sandbox.url("dest")),
            options: FileOperationOptions(defaultConflictAction: .replace)
        )

        #expect(result.failures.count == 1)
        #expect(sandbox.read("dest/x") == "헌것")
        #expect(sandbox.names(in: "dest") == ["x"])
        #expect(sandbox.read("src/x/locked.txt") == "잠김")
    }

    // MARK: - 권한

    /// 쓰기 금지 폴더가 든 폴더도 복사된다(권한은 사본에도 그대로).
    @Test func copiesFolderContainingReadOnlySubfolder() async throws {
        try sandbox.file("src/dir/ro/b.txt", "비")
        try sandbox.makeReadOnly("src/dir/ro")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([sandbox.url("src/dir")], to: dest))

        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/dir/ro/b.txt") == "비")
        #expect(sandbox.leftovers(in: "dest").isEmpty)
        let mode = try FileManager.default.attributesOfItem(atPath: sandbox.url("dest/dir/ro").path)[.posixPermissions] as? Int
        #expect(mode == 0o555)
    }

    /// 잠긴 하위 폴더가 든 폴더도 복사되고, 사본의 하위 폴더도 잠겨 있다.
    @Test func copiesFolderContainingLockedSubfolder() async throws {
        try sandbox.file("src/dir/locked/b.txt", "비")
        try sandbox.lock("src/dir/locked")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([sandbox.url("src/dir")], to: dest))

        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/dir/locked/b.txt") == "비")
        #expect(sandbox.leftovers(in: "dest").isEmpty)
        let attributes = try FileManager.default.attributesOfItem(atPath: sandbox.url("dest/dir/locked").path)
        #expect(attributes[.immutable] as? Bool == true)
    }

    // MARK: - 다른 볼륨으로 이동(복사 후 삭제)

    /// 원본의 상위 폴더가 쓰기 금지면 원본 폴더를 지울 수 없다. 안의 항목을 지우다 말면 원본이 비고,
    /// 실행 취소는 유일한 사본을 휴지통으로 보내 버린다. 원본은 손대지 않고 남아야 한다.
    @Test func crossVolumeMoveFromReadOnlyFolderKeepsSourceIntact() async throws {
        try sandbox.file("src/dir/a.txt", "에이")
        try sandbox.file("src/dir/sub/b.txt", "비")
        try sandbox.makeReadOnly("src")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([sandbox.url("src/dir")], to: dest), options: .crossVolume)

        #expect(result.failures.map(\.kind) == [.permissionDenied])
        #expect(sandbox.read("src/dir/a.txt") == "에이")
        #expect(sandbox.read("src/dir/sub/b.txt") == "비")
        #expect(sandbox.leftovers(in: "src").isEmpty)

        _ = await sandbox.undo()

        #expect(sandbox.read("src/dir/a.txt") == "에이")
        #expect(sandbox.read("src/dir/sub/b.txt") == "비")
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    /// 원본 안에 지울 수 없는 항목(쓰기 금지 폴더 안의 파일)이 있어 원본을 일부만 지웠다면,
    /// 사본이 유일한 온전한 사본이다. 실행 취소가 그것을 휴지통으로 보내면 안 되고, 원본 쪽에 숨김 항목도 남지 않는다.
    @Test func crossVolumeMoveWithUndeletableChildNeverLeavesDataOnlyInTrash() async throws {
        try sandbox.file("src/dir/a.txt", "에이")
        try sandbox.file("src/dir/ro/b.txt", "비")
        try sandbox.file("src/dir/z.txt", "지")
        try sandbox.makeReadOnly("src/dir/ro")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([sandbox.url("src/dir")], to: dest), options: .crossVolume)

        #expect(result.failures.count == 1)
        #expect(sandbox.leftovers(in: "src").isEmpty)
        #expect(sandbox.read("dest/dir/a.txt") == "에이")
        #expect(sandbox.read("dest/dir/ro/b.txt") == "비")
        #expect(sandbox.read("dest/dir/z.txt") == "지")

        _ = await sandbox.undo()

        for (name, contents) in [("a.txt", "에이"), ("ro/b.txt", "비"), ("z.txt", "지")] {
            #expect((sandbox.read("src/dir/\(name)") ?? sandbox.read("dest/dir/\(name)")) == contents)
        }
    }

    /// 원본을 지울 수 없을 때(파일, 원본 폴더 쓰기 금지)는 사본만 생긴 것이므로 실행 취소가 사본을 치운다.
    @Test func crossVolumeMoveOfUndeletableFileUndoRemovesOnlyTheCopy() async throws {
        try sandbox.file("src/a.txt", "에이")
        try sandbox.makeReadOnly("src")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([sandbox.url("src/a.txt")], to: dest), options: .crossVolume)

        #expect(result.failures.count == 1)
        #expect(sandbox.read("src/a.txt") == "에이")
        #expect(sandbox.read("dest/a.txt") == "에이")

        _ = await sandbox.undo()

        #expect(sandbox.read("src/a.txt") == "에이")
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    /// 복사가 끝나기 전에 실패하면(읽을 수 없는 파일) 원본은 하나도 지우지 않는다.
    @Test func crossVolumeMoveStopsBeforeDeletingWhenCopyFails() async throws {
        try sandbox.file("src/dir/a.txt", "에이")
        try sandbox.file("src/dir/secret.txt", "비밀")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: sandbox.url("src/dir/secret.txt").path)
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([sandbox.url("src/dir")], to: dest), options: .crossVolume)

        #expect(result.failures.count == 1)
        #expect(sandbox.read("src/dir/a.txt") == "에이")
        #expect(sandbox.exists("src/dir/secret.txt"))
        #expect(sandbox.names(in: "dest").isEmpty)
    }
}
