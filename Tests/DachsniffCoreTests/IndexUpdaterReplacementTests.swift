import Testing
import Foundation
@testable import DachsniffCore

/// 폴더가 통째로 바뀌거나 옮겨지는 경우와 이름의 대소문자만 바뀌는 경우. FSEvents는 폴더의 이벤트만 주고
/// 그 안쪽 항목의 이벤트는 주지 않는다. 반영한 인덱스가 디스크와 같은지 본다.
@Suite final class IndexUpdaterReplacementTests {
    private let tree: TemporaryTree
    private let index = FileIndex()
    private let updater: IndexUpdater
    private var nextID: UInt64 = 100

    init() throws {
        tree = try TemporaryTree("replacement")
        try tree.makeFile("build/old/only-old.txt")
        try tree.makeFile("staging/new/only-new.txt")
        try tree.makeFile("docs/deep/readme.txt")
        IndexBuilder(index: index).build(roots: [tree.path])
        updater = IndexUpdater(index: index, lastEventID: 99)
    }

    private func event(_ relative: String, _ flags: FileEventFlags, inode: UInt64? = nil) -> FileEvent {
        nextID += 1
        return FileEvent(path: tree.fullPath(relative), flags: flags, id: nextID, inode: inode)
    }

    private func inode(_ relative: String) -> UInt64 {
        var info = stat()
        lstat(tree.fullPath(relative), &info)
        return UInt64(info.st_ino)
    }

    private func expectIndexMatchesDisk(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let disk = try FileManager.default.subpathsOfDirectory(atPath: tree.path).map(tree.fullPath).sorted()
        #expect(try index.allPaths() == disk, sourceLocation: sourceLocation)
    }

    /// 문턱이 3이면 한 폴더에 변경이 몰려 그 폴더를 한 번만 다시 읽는 길로 간다.
    @Test(arguments: [32, 3]) func aFolderReplacedByAnotherTakesItsContents(rescanThreshold: Int) throws {
        updater.directoryRescanThreshold = rescanThreshold
        let old = inode("build"), new = inode("staging")
        try tree.move("build", "build.old")
        try tree.move("staging", "build")

        updater.apply([
            event("build", [.renamed, .isDirectory], inode: new),
            event("build.old", [.renamed, .isDirectory], inode: old),
            event("staging", [.renamed, .isDirectory], inode: new),
        ])

        try expectIndexMatchesDisk()
    }

    @Test func aFolderClonedOverADeletedOneTakesItsContents() throws {
        try tree.remove("build")
        try FileManager.default.copyItem(at: tree.url("staging"), to: tree.url("build"))

        updater.apply([
            event("build/old/only-old.txt", [.removed, .isFile]),
            event("build/old", [.removed, .isDirectory]),
            event("build", [.removed, .created, .cloned, .isDirectory]),
        ])

        try expectIndexMatchesDisk()
    }

    /// 옮기기 직전의 변경은 이미 없는 옛 경로로 온다.
    @Test func changesMadeJustBeforeAFolderMoveAreKept() throws {
        let node = inode("docs")
        try tree.makeFile("docs/deep/added.txt")
        try tree.remove("docs/deep/readme.txt")
        try tree.move("docs", "manual")

        updater.apply([
            event("docs/deep/added.txt", [.created, .isFile]),
            event("docs/deep/readme.txt", [.removed, .isFile]),
            event("docs", [.renamed, .isDirectory], inode: node),
            event("manual", [.renamed, .isDirectory], inode: node),
        ])

        try expectIndexMatchesDisk()
    }

    /// 대소문자를 가리지 않는 볼륨에서는 옛 이름으로도 파일이 열린다. 두 이벤트가 다른 묶음으로 나뉘어 올 수도 있다.
    @Test(arguments: [true, false]) func aCaseOnlyRenameLeavesOnlyTheNewName(inOneBatch: Bool) throws {
        let node = inode("docs")
        #expect(rename(tree.fullPath("docs"), tree.fullPath("DOCS")) == 0)
        let events = [
            event("docs", [.renamed, .isDirectory], inode: node),
            event("DOCS", [.renamed, .isDirectory], inode: node),
        ]

        if inOneBatch {
            updater.apply(events)
        } else {
            for event in events { updater.apply([event]) }
        }

        try expectIndexMatchesDisk()
    }

    @Test func anUnknownNameStoredInAnotherCaseAddsTheStoredName() throws {
        try tree.makeFile("docs/Added.txt")

        updater.apply([event("docs/added.txt", [.renamed, .isFile])])

        try expectIndexMatchesDisk()
    }

    @Test func aNameCreatedAgainInAnotherCaseReplacesTheOldOne() throws {
        try tree.remove("docs/deep/readme.txt")
        try tree.makeFile("docs/deep/README.txt")

        updater.apply([
            event("docs/deep/readme.txt", [.removed, .isFile]),
            event("docs/deep/README.txt", [.created, .isFile]),
        ])

        try expectIndexMatchesDisk()
    }
}
