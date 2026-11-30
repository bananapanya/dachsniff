import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FileInfoLoaderTests {
    private let tree: SystemTempTree
    private let loader = FileInfoLoader()

    init() throws {
        tree = try SystemTempTree()
    }

    @Test func readsBasicFileFields() throws {
        let url = try tree.file("report.txt", bytes: 1234)

        let info = try loader.load(url)

        #expect(info.fileName == "report.txt")
        #expect(info.pathExtension == "txt")
        #expect(info.size == 1234)
        #expect((info.sizeOnDisk ?? 0) >= 1234)
        #expect(!info.kind.isEmpty)
        #expect(info.parentURL.path == tree.root.path)
        #expect(info.parentPath == tree.root.path)
        #expect(!info.isDirectory && !info.isPackage && !info.isSymbolicLink && !info.isAlias)
        #expect(!info.isLocked && !info.isHidden)
        #expect(info.linkTarget == nil)
        #expect(info.whereFroms.isEmpty)
        #expect(info.comment == nil)
        #expect(info.createdAt != nil && info.modifiedAt != nil && info.lastOpenedAt != nil)
        #expect(info.ownerName == NSUserName())
        #expect(info.groupName?.isEmpty == false)
        #expect(info.permissions != nil)
        #expect(info.volumeName?.isEmpty == false)
        #expect((info.volumeAvailableCapacity ?? 0) > 0)
        #expect((info.volumeTotalCapacity ?? 0) > 0)
    }

    @Test func foldersHaveNoSizeAndNeedCalculation() throws {
        let url = try tree.folder("Docs")

        let info = try loader.load(url)

        #expect(info.isDirectory)
        #expect(info.size == nil && info.sizeOnDisk == nil)
        #expect(info.needsFolderSize)
    }

    @Test func dotFilesAreHidden() throws {
        let info = try loader.load(try tree.file(".secret"))

        #expect(info.isHidden)
    }

    @Test func symlinkReportsTargetWithoutFollowingIt() throws {
        let target = try tree.folder("real")
        let link = tree.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "real")

        let info = try loader.load(link)

        #expect(info.isSymbolicLink)
        #expect(!info.isDirectory)
        #expect(info.linkTarget?.path == target.path)
    }

    @Test func throwsForMissingItem() {
        let missing = tree.root.appendingPathComponent("nope.txt")

        #expect(throws: (any Error).self) { try loader.load(missing) }
    }

    @Test func readsWhereFromsAndCommentFromExtendedAttributes() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("download.zip")
        try ExtendedAttributes.writePropertyList(
            ["https://example.com/a.zip", "https://example.com/"], name: ExtendedAttributes.whereFroms, at: url)
        try FileAttributeEditor().setComment("메모입니다", at: url)

        let info = try loader.load(url)

        #expect(info.whereFroms == ["https://example.com/a.zip", "https://example.com/"])
        #expect(info.comment == "메모입니다")
    }

    @Test func reflectsLockHiddenAndPermissionChanges() throws {
        let url = try tree.file("a.txt")
        let editor = FileAttributeEditor()
        try editor.setPermissions(PosixPermissions(mode: 0o640), at: url)
        try editor.setHidden(true, at: url)
        try editor.setLocked(true, at: url)

        let info = try loader.load(url)

        #expect(info.isLocked)
        #expect(info.isHidden)
        #expect(info.permissions == PosixPermissions(mode: 0o640))
        #expect(info.permissions?.access(for: .group) == .readOnly)
        #expect(info.permissions?.access(for: .others) == FileAccess.none)
    }

    @Test func summaryCountsAndTotalsFiles() throws {
        let urls = [try tree.file("a.txt", bytes: 100), try tree.file("b.txt", bytes: 250), try tree.folder("dir")]

        let summary = loader.summary(for: urls)

        #expect(summary.count == 3)
        #expect(summary.folderCount == 1)
        #expect(summary.totalSize == 350)
        #expect(summary.totalSizeOnDisk >= 350)
        #expect(summary.foldersNeedingSize == [urls[2]])
        #expect(summary.commonKind == nil)
    }

    @Test func summaryHasCommonKindForSameKinds() throws {
        let urls = [try tree.file("a.txt", bytes: 1), try tree.file("b.txt", bytes: 2)]

        let summary = loader.summary(for: urls)

        #expect(summary.commonKind != nil)
    }

    @Test func multiLoadReportsFailuresSeparately() throws {
        let good = try tree.file("good.txt")
        let missing = tree.root.appendingPathComponent("missing.txt")

        let result = loader.load([good, missing])

        #expect(result.infos.map(\.url) == [good])
        #expect(result.failures.keys.contains(missing))
    }
}
