import Testing
import Foundation
@testable import DachsniffCore

@Suite struct FolderSizeTableTests {
    /// /r 아래: a/(x 10, b/(y 20, z 30)), c/(빈 폴더), top 5. 숫자는 할당 크기이고,
    /// 논리 크기는 일부러 다르게(1000배) 넣어 합이 할당 크기로 나오는지 본다.
    private func makeSizedIndex() -> (FileIndex, FileIndex.EntryID) {
        let index = FileIndex()
        let root = index.addRoot(path: "/r")
        func file(_ name: String, _ parent: FileIndex.EntryID, _ allocated: Int64) {
            index.insert(name: name, under: parent, isDirectory: false, size: allocated * 1_000, allocatedSize: allocated)
        }
        let a = index.insert(name: "a", under: root, isDirectory: true)!
        file("x", a, 10)
        let b = index.insert(name: "b", under: a, isDirectory: true)!
        file("y", b, 20)
        file("z", b, 30)
        index.insert(name: "c", under: root, isDirectory: true)
        file("top", root, 5)
        return (index, root)
    }

    @Test func sumsEveryFileBelowEachFolder() {
        let (index, _) = makeSizedIndex()
        let table = index.folderSizes()

        #expect(table.size(ofFolderAt: "/r") == 65)
        #expect(table.size(ofFolderAt: "/r/a") == 60)
        #expect(table.size(ofFolderAt: "/r/a/b") == 50)
        #expect(table.size(ofFolderAt: "/r/c") == 0)
        #expect(table.size(ofFolderAt: "/r/top") == nil)
        #expect(table.size(ofFolderAt: "/elsewhere") == nil)
    }

    /// 성긴 파일(논리 크기는 크고 디스크에는 조금만 쓴 파일)은 할당 크기만큼만 센다.
    @Test func sparseFileCountsItsAllocatedSize() throws {
        let (index, _) = makeSizedIndex()
        let c = try #require(index.lookup(path: "/r/c"))
        let disk = try #require(index.insert(
            name: "Docker.raw", under: c, isDirectory: false, size: 926_000_000_000, allocatedSize: 115_000
        ))

        let table = index.folderSizes()
        #expect(table.size(ofFolderAt: "/r/c") == 115_000)
        #expect(table.size(ofFolderAt: "/r") == 115_065)
        // 퀵서치가 보여 주는 크기는 논리 크기 그대로다.
        #expect(index.entry(disk)?.size == 926_000_000_000)
        #expect(index.entry(disk)?.allocatedSize == 115_000)
    }

    @Test func listsChildFolderSizesOnly() {
        let (index, _) = makeSizedIndex()
        let sizes = index.folderSizes().childFolderSizes(ofFolderAt: "/r")

        #expect(sizes == ["a": 60, "c": 0])
    }

    /// 칸을 다시 쓰고 항목을 옮기면 부모가 자식보다 뒤 번호가 된다. 번호 순서에 기대지 않아야 한다.
    @Test func handlesParentsWithHigherSlotNumbersThanChildren() throws {
        let (index, root) = makeSizedIndex()
        let a = try #require(index.lookup(path: "/r/a"))
        let late = try #require(index.insert(name: "late", under: root, isDirectory: true))
        index.move(a, to: late)

        let table = index.folderSizes()
        #expect(table.size(ofFolderAt: "/r/late") == 60)
        #expect(table.size(ofFolderAt: "/r/late/a/b") == 50)
        #expect(table.size(ofFolderAt: "/r") == 65)
    }

    @Test func keepsSeparateRootsApart() {
        let (index, _) = makeSizedIndex()
        let volume = index.addRoot(path: "/Volumes/USB")
        index.insert(name: "big", under: volume, isDirectory: false, size: 9_999, allocatedSize: 1_000)

        let table = index.folderSizes()
        #expect(table.size(ofFolderAt: "/Volumes/USB") == 1_000)
        #expect(table.size(ofFolderAt: "/r") == 65)
    }

    @Test func becomesStaleWhenTheIndexChanges() throws {
        let (index, _) = makeSizedIndex()
        let table = index.folderSizes()
        #expect(table.isCurrent)

        index.insert(name: "w", under: try #require(index.lookup(path: "/r/c")), isDirectory: false, size: 7)
        #expect(!table.isCurrent)
        #expect(index.folderSizes().size(ofFolderAt: "/r/c") == 7)
    }

    @Test func fillsFolderItemsAndLeavesFilesAlone() {
        let (index, _) = makeSizedIndex()
        let items = [
            FileItem(url: URL(fileURLWithPath: "/r/a"), name: "a", isDirectory: true),
            FileItem(url: URL(fileURLWithPath: "/r/top"), name: "top", isDirectory: false, size: 5_000),
            FileItem(url: URL(fileURLWithPath: "/r/new"), name: "new", isDirectory: true),
        ]

        let filled = index.folderSizes().filling(items, inFolderAt: "/r")

        #expect(filled.map(\.size) == [60, 5_000, nil])
        #expect(filled[0].name == "a" && filled[0].isDirectory)
    }

    /// 디스크의 이름은 NFD(맥에서 만든 한글)일 수 있고 목록의 이름은 NFC일 수 있다.
    @Test func matchesNamesAcrossUnicodeNormalization() {
        let index = FileIndex()
        let root = index.addRoot(path: "/r")
        let decomposed = "사진".decomposedStringWithCanonicalMapping
        let folder = index.insert(name: decomposed, under: root, isDirectory: true)!
        index.insert(name: "p", under: folder, isDirectory: false, size: 3)

        let item = FileItem(url: URL(fileURLWithPath: "/r/사진"), name: "사진", isDirectory: true)
        #expect(index.folderSizes().filling([item], inFolderAt: "/r").first?.size == 3)
    }

    @Test func tableDoesNotKeepTheIndexAlive() {
        var index: FileIndex? = makeSizedIndex().0
        let table = index!.folderSizes()
        index = nil

        #expect(table.size(ofFolderAt: "/r") == nil)
        #expect(!table.isCurrent)
    }
}
