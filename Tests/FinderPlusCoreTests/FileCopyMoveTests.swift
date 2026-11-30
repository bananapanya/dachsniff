import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FileCopyMoveTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    // MARK: - 복사

    @Test func copiesFilesAndFoldersIntoFolder() async throws {
        let file = try sandbox.file("src/a.txt", "에이")
        try sandbox.file("src/dir/inner/b.txt", "비")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([file, sandbox.url("src/dir")], to: dest))

        #expect(result.outcome == .completed)
        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/a.txt") == "에이")
        #expect(sandbox.read("dest/dir/inner/b.txt") == "비")
        #expect(sandbox.read("src/a.txt") == "에이")
        #expect(result.resultURLs.map(\.lastPathComponent) == ["a.txt", "dir"])
        #expect(result.record.effects == [.created(dest.appendingPathComponent("a.txt")),
                                          .created(dest.appendingPathComponent("dir"))])
        #expect(sandbox.names(in: "dest") == ["a.txt", "dir"])
    }

    @Test func preservesMetadataExtendedAttributesAndSymlinks() async throws {
        let file = try sandbox.file("src/dir/a.txt")
        #expect(setxattr(file.path, "com.finderplus.test", "값", 3, 0, 0) == 0)
        let fork = Data([1, 2, 3, 4])
        _ = fork.withUnsafeBytes { setxattr(file.path, XATTR_RESOURCEFORK_NAME, $0.baseAddress, 4, 0, 0) }
        // 리소스 포크를 쓰면 수정일이 바뀌므로 날짜는 마지막에 정한다.
        let modified = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: modified, .creationDate: modified], ofItemAtPath: file.path)
        try FileManager.default.createSymbolicLink(atPath: sandbox.url("src/dir/link").path, withDestinationPath: "a.txt")
        let dest = try sandbox.folder("dest")

        _ = await sandbox.run(.copy([sandbox.url("src/dir")], to: dest))

        let copy = sandbox.url("dest/dir/a.txt")
        let attributes = try FileManager.default.attributesOfItem(atPath: copy.path)
        #expect(attributes[.modificationDate] as? Date == modified)
        #expect(attributes[.creationDate] as? Date == modified)
        var buffer = [UInt8](repeating: 0, count: 8)
        #expect(getxattr(copy.path, "com.finderplus.test", &buffer, 8, 0, 0) == 3)
        #expect(getxattr(copy.path, XATTR_RESOURCEFORK_NAME, &buffer, 8, 0, XATTR_NOFOLLOW) == 4)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: sandbox.url("dest/dir/link").path) == "a.txt")
    }

    @Test func copiesLockedFileKeepingLock() async throws {
        let file = try sandbox.file("src/locked.txt")
        let dest = try sandbox.folder("dest")
        let copy = dest.appendingPathComponent("locked.txt")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file.path)
        defer {
            for url in [file, copy] {
                try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: url.path)
            }
        }

        let result = await sandbox.run(.copy([file], to: dest))

        #expect(result.failures.isEmpty)
        let attributes = try FileManager.default.attributesOfItem(atPath: copy.path)
        #expect(attributes[.immutable] as? Bool == true)
    }

    @Test func copyingIntoSameFolderMakesDuplicate() async throws {
        let file = try sandbox.file("a.txt")

        let first = await sandbox.run(.copy([file], to: sandbox.root))
        let second = await sandbox.run(.copy([file], to: sandbox.root))

        #expect(first.resultURLs.map(\.lastPathComponent) == ["a 복사본.txt"])
        #expect(second.resultURLs.map(\.lastPathComponent) == ["a 복사본 2.txt"])
    }

    @Test func duplicateUsesFinderNames() async throws {
        let file = try sandbox.file("a.txt")
        let folder = try sandbox.folder("폴더")

        let result = await sandbox.run(.duplicate([file, folder]))

        #expect(result.resultURLs.map(\.lastPathComponent) == ["a 복사본.txt", "폴더 복사본"])
        #expect(sandbox.names() == ["a 복사본.txt", "a.txt", "폴더", "폴더 복사본"])
    }

    // MARK: - 이동

    @Test func movesWithinVolumeByRenaming() async throws {
        let file = try sandbox.file("src/a.txt")
        let inode = try #require(FileSystemPrimitives.lstatInfo(file)).st_ino
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([file], to: dest))

        let moved = dest.appendingPathComponent("a.txt")
        #expect(!sandbox.exists("src/a.txt"))
        #expect(FileSystemPrimitives.lstatInfo(moved)?.st_ino == inode)
        #expect(result.record.effects == [.moved(from: file, to: moved)])
        #expect(result.resultURLs == [moved])
    }

    @Test func movesAcrossVolumesByCopyingThenDeleting() async throws {
        try sandbox.file("src/dir/a.txt", "에이")
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.forcesCrossVolumeMoves = true

        let result = await sandbox.run(.move([sandbox.url("src/dir")], to: dest), options: options)

        #expect(result.failures.isEmpty)
        #expect(!sandbox.exists("src/dir"))
        #expect(sandbox.read("dest/dir/a.txt") == "에이")
        #expect(result.record.effects == [.moved(from: sandbox.url("src/dir"), to: dest.appendingPathComponent("dir"))])
        #expect(result.progress.completedItems == 2)
    }

    @Test func movingIntoOwnFolderIsNoOp() async throws {
        let file = try sandbox.file("a.txt")

        let result = await sandbox.run(.move([file], to: sandbox.root))

        #expect(result.failures.isEmpty)
        #expect(result.record.effects.isEmpty)
        #expect(result.resultURLs == [file])
        #expect(sandbox.names() == ["a.txt"])
    }

    // MARK: - 방어

    @Test func refusesToCopyOrMoveFolderIntoItself() async throws {
        let folder = try sandbox.folder("a")
        let child = try sandbox.folder("a/b")

        let intoSelf = await sandbox.run(.copy([folder], to: folder))
        let intoChild = await sandbox.run(.move([folder], to: child))

        #expect(intoSelf.failures.map(\.kind) == [.destinationInsideSource])
        #expect(intoChild.failures.map(\.kind) == [.destinationInsideSource])
        #expect(sandbox.names(in: "a") == ["b"])
        #expect(sandbox.names(in: "a/b").isEmpty)
    }

    @Test func refusesDescendantGuardThroughSymlinkedPath() async throws {
        let folder = try sandbox.folder("a")
        try sandbox.folder("a/b")
        try FileManager.default.createSymbolicLink(at: sandbox.url("shortcut"), withDestinationURL: sandbox.url("a/b"))

        let result = await sandbox.run(.copy([folder], to: sandbox.url("shortcut")))

        #expect(result.failures.map(\.kind) == [.destinationInsideSource])
    }

    // MARK: - 항목별 실패

    @Test func continuesPastFailedItems() async throws {
        let missing = sandbox.url("missing.txt")
        let good = try sandbox.file("good.txt")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([missing, good], to: dest))

        #expect(result.outcome == .completed)
        #expect(result.failures.count == 1)
        #expect(result.failures.first?.kind == .notFound)
        #expect(result.failures.first?.url == missing)
        #expect(result.failures.first?.message == "“missing.txt” 항목을 찾을 수 없습니다.")
        #expect(sandbox.names(in: "dest") == ["good.txt"])
    }

    @Test func reportsPermissionDenied() async throws {
        let file = try sandbox.file("a.txt")
        let locked = try sandbox.readOnlyFolder("locked")

        let result = await sandbox.run(.copy([file], to: locked))

        #expect(result.failures.map(\.kind) == [.permissionDenied])
        #expect(sandbox.names(in: "locked").isEmpty)
    }

    @Test func classifiesSystemErrors() {
        let url = URL(fileURLWithPath: "/x")
        func kind(_ domain: String, _ code: Int) -> FileOperationError.Kind {
            FileOperationError.classify(NSError(domain: domain, code: code), url: url).kind
        }
        #expect(kind(NSPOSIXErrorDomain, Int(EROFS)) == .readOnlyVolume)
        #expect(kind(NSPOSIXErrorDomain, Int(ENOSPC)) == .diskFull)
        #expect(kind(NSPOSIXErrorDomain, Int(EACCES)) == .permissionDenied)
        #expect(kind(NSCocoaErrorDomain, NSFileWriteVolumeReadOnlyError) == .readOnlyVolume)
        #expect(kind(NSCocoaErrorDomain, NSFileWriteOutOfSpaceError) == .diskFull)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
        ])
        #expect(FileOperationError.classify(wrapped, url: url).kind == .diskFull)
    }

    // MARK: - 붙여넣기·드롭

    @Test func pendingTransferBuildsOperation() throws {
        let file = try sandbox.file("a.txt")
        let dest = try sandbox.folder("dest")
        let cut = PendingTransfer(urls: [file], intent: .move)

        #expect(cut.pasteOperation(into: dest) == .move([file], to: dest))
        #expect(cut.clearsAfterPaste)
        #expect(PendingTransfer(urls: [sandbox.url("gone")], intent: .copy).existingOnly() == nil)
    }

    @Test func dropIntentFollowsFinderRules() throws {
        let file = try sandbox.file("a.txt")
        let dest = try sandbox.folder("dest")

        #expect(TransferIntent.forDrop(sources: [file], into: dest) == .move)
        #expect(TransferIntent.forDrop(sources: [file], into: dest, optionKey: true) == .copy)
        #expect(TransferIntent.forDrop(sources: [file], into: dest, commandKey: true) == .move)
    }
}
