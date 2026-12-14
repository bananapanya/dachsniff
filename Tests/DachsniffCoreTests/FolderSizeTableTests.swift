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

    /// 표는 다시 세지 않아도 색인의 변경을 그대로 따라간다.
    @Test func followsIndexChangesWithoutRecounting() throws {
        let (index, _) = makeSizedIndex()
        let table = index.folderSizes()
        let c = try #require(index.lookup(path: "/r/c"))
        let w = try #require(index.insert(name: "w", under: c, isDirectory: false, size: 7))
        #expect(table.size(ofFolderAt: "/r/c") == 7)
        #expect(table.size(ofFolderAt: "/r") == 72)

        index.updateAttributes(w, size: 100, modificationDate: Date())
        #expect(table.size(ofFolderAt: "/r") == 165)

        let a = try #require(index.lookup(path: "/r/a"))
        index.move(a, to: c)
        #expect(table.size(ofFolderAt: "/r/c") == 160)
        #expect(table.size(ofFolderAt: "/r/c/a/b") == 50)

        index.remove(a)
        #expect(table.size(ofFolderAt: "/r/c") == 100)
        #expect(table.size(ofFolderAt: "/r") == 105)
    }

    /// 파일이 폴더로(또는 반대로) 바뀌면 자기 몫이 빠지거나 더해진다.
    @Test func kindChangeMovesTheOwnShare() throws {
        let (index, _) = makeSizedIndex()
        let top = try #require(index.lookup(path: "/r/top"))
        index.write { store in
            _ = store.setAttributes(top, kind: .directory, size: 0, allocated: 5, modified: 0)
        }
        #expect(index.folderSizes().size(ofFolderAt: "/r") == 60)
        #expect(index.folderSizes().size(ofFolderAt: "/r/top") == 0)
    }

    /// 아무렇게나 고쳐도 늘 고쳐 온 합이 처음부터 센 합과 같다.
    @Test func runningTotalsMatchAFullRecountAfterRandomChanges() throws {
        var generator = SystemRandomNumberGenerator()
        let index = FileIndex()
        let roots = [index.addRoot(path: "/r"), index.addRoot(path: "/Volumes/V")]
        var folders = roots
        var all: [FileIndex.EntryID] = []
        for step in 0..<3_000 {
            let live = all.filter { index.entry($0) != nil }
            switch Int.random(in: 0..<10, using: &generator) {
            case 0..<5:
                let parent = folders.randomElement(using: &generator)!
                guard index.entry(parent)?.isDirectory == true else { continue }
                let isDirectory = Bool.random(using: &generator)
                if let id = index.insert(
                    name: "n\(step)", under: parent, isDirectory: isDirectory,
                    size: Int64.random(in: 0...1_000, using: &generator),
                    allocatedSize: Int64.random(in: -5...1_000, using: &generator)
                ) {
                    all.append(id)
                    if isDirectory { folders.append(id) }
                }
            case 5:
                if let id = live.randomElement(using: &generator) { index.remove(id) }
            case 6, 7:
                if let id = live.randomElement(using: &generator),
                   let target = folders.filter({ index.entry($0)?.isDirectory == true }).randomElement(using: &generator) {
                    index.move(id, to: target)
                }
            default:
                if let id = live.randomElement(using: &generator) {
                    let kind: EntryFlags = Bool.random(using: &generator) ? .directory : []
                    index.write { store in
                        _ = store.setAttributes(id, kind: kind, size: 1, allocated: Int64.random(in: 0...500, using: &generator),
                                            modified: 0)
                    }
                }
            }
        }
        index.read { store in
            let recount = store.computeSubtreeTotals()!
            for slot in 0..<store.slotCount where store.isLive(IndexStore.ID(slot)) {
                #expect(store.subtreeAllocated[slot] == recount[slot], "slot \(slot)")
            }
        }
    }

    @Test func refreshClearsSizesOutsideTheIndex() {
        let (index, _) = makeSizedIndex()
        let folder = FileItem(url: URL(fileURLWithPath: "/r/new"), name: "new", isDirectory: true, size: 123)
        let sizes = index.folderSizes()
        #expect(sizes.filling([folder], inFolderAt: "/r").first?.size == nil)
        #expect(sizes.filling([folder], inFolderAt: "/missing", waiting: true)?.items.first?.size == nil)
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
        #expect(!table.isAlive)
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
}
