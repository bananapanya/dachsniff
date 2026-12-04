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

    /// 폴더를 여는 길(`waiting: false`)은 색인을 고치는 동안 기다리지 않고 nil을 준다. 기다리는 쪽은 크기를 채운다.
    @Test func nonWaitingFillGivesUpWhileTheIndexIsBeingWritten() throws {
        let (index, _) = makeSizedIndex()
        let table = index.folderSizes()
        let items = [FileItem(url: URL(fileURLWithPath: "/r/a"), name: "a", isDirectory: true)]

        let free = try #require(table.filling(items, inFolderAt: "/r", waiting: false))
        #expect(free.items.first?.size == 60)
        #expect(free.folderBytes == 65)

        let writing = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            index.write { _ in
                writing.signal()
                release.wait()
            }
            done.signal()
        }
        writing.wait()
        #expect(table.filling(items, inFolderAt: "/r", waiting: false) == nil)
        release.signal()
        done.wait()
        #expect(table.filling(items, inFolderAt: "/r", waiting: false)?.items.first?.size == 60)
    }

    /// 쓰기를 기다리는 쪽이 있으면(macOS는 쓰기 우선) 기다리지 않는 읽기도 물러난다. 읽기 하나가 잠금을 들고 있고
    /// 쓰기가 그 뒤에 서 있는 동안 폴더를 열어도 멈추지 않아야 한다.
    @Test func nonWaitingReadDoesNotQueueBehindAWaitingWriter() throws {
        let (index, _) = makeSizedIndex()
        let table = index.folderSizes()
        let reading = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            index.read { _ in
                reading.signal()
                release.wait()
            }
            done.signal()
        }
        reading.wait()
        DispatchQueue.global().async {
            index.write { _ in }
            done.signal()
        }
        Thread.sleep(forTimeInterval: 0.05)  // 쓰기가 줄을 서게 둔다.

        let start = DispatchTime.now()
        _ = table.filling([], inFolderAt: "/r", waiting: false)
        #expect(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds < 20_000_000)
        release.signal()
        done.wait()
        done.wait()
    }

    /// 세는 동안 잠금을 들고 있지 않는다: 센 뒤의 변경은 표를 낡게만 하고, 다시 세면 반영된다.
    @Test func countingTakesASnapshotAndLaterWritesDoNotLeakIn() throws {
        let (index, _) = makeSizedIndex()
        let tree = index.lock.read { FileIndex.SizeTree(index.store) }
        index.insert(name: "w", under: try #require(index.lookup(path: "/r/c")), isDirectory: false,
                     size: 7, allocatedSize: 7)

        let totals = FileIndex.subtreeTotals(tree)
        let root = try #require(index.lookup(path: "/r"))
        #expect(totals[Int(root)] == 65)
        #expect(index.folderSizes().size(ofFolderAt: "/r") == 72)
    }
}
