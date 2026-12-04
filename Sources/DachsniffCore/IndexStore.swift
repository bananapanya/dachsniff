import Foundation

/// 인덱스 항목 하나의 상태 비트.
struct EntryFlags: OptionSet {
    let rawValue: UInt8

    /// 사용 중인 칸. 지워진 칸은 0이다.
    static let live = EntryFlags(rawValue: 1 << 0)
    static let directory = EntryFlags(rawValue: 1 << 1)
    static let symlink = EntryFlags(rawValue: 1 << 2)
    /// 자신이나 상위 중 하나가 숨김이다.
    static let hidden = EntryFlags(rawValue: 1 << 3)
    /// 자신이 숨김이다(`.`으로 시작하거나 `UF_HIDDEN`).
    static let selfHidden = EntryFlags(rawValue: 1 << 4)
    /// 색인 루트. 이름 자리에 전체 경로를 담는다.
    static let root = EntryFlags(rawValue: 1 << 5)
}

/// 인덱스의 저장소. 항목별 속성을 배열 여러 개(struct of arrays)에 나눠 담는다.
///
/// - 이름은 `bytes` 한 버퍼에 이어 붙이고 항목은 오프셋과 길이만 가진다. 접은 이름이 원래 이름과 같으면
///   같은 바이트를 가리킨다.
/// - 경로 대신 부모 링크를 두고, 자식은 `firstChild`/`nextSibling` 연결 목록으로 찾는다.
/// - 지운 칸은 `freeList`로 다시 쓴다. 이름을 바꾸면 옛 바이트는 버려지고(`garbageBytes`) `compact()`가 회수한다.
///
/// 스레드 안전하지 않다. `FileIndex`가 읽기/쓰기 잠금으로 감싼다.
final class IndexStore {
    typealias ID = UInt32
    static let none: ID = .max

    var parent: [ID] = []
    var firstChild: [ID] = []
    var nextSibling: [ID] = []
    var nameOffset: [UInt32] = []
    var nameLength: [UInt16] = []
    var foldOffset: [UInt32] = []
    var foldLength: [UInt16] = []
    /// 논리 크기. 퀵서치 결과가 보여 주고 정렬한다.
    var size: [Int64] = []
    /// 디스크에서 차지하는 크기(할당 크기). 폴더 크기 합(`subtreeAllocated`)에 쓴다.
    var allocated: [Int64] = []
    /// 자기와 아래 전체의 할당 크기 합(`FolderSizeTable`이 읽는다). 파일은 자기 크기, 폴더는 0에 자식들의 합을 더한다.
    /// 항목을 붙이고 떼고 크기를 고칠 때마다 상위 폴더들에 차이만 더한다(`addToAncestors`). 다시 세지 않는다.
    /// 스냅숏에는 저장하지 않고 읽을 때 한 번 센다(`computeSubtreeTotals`).
    var subtreeAllocated: [Int64] = []
    /// 1970년 기준 초.
    var modified: [Int64] = []
    var flags: [UInt8] = []
    /// 루트에서의 깊이. 255에서 멈춘다. 검색 순위("짧은 경로 먼저")에 쓴다.
    var depth: [UInt8] = []
    /// 접은 이름에 들어 있는 글자 종류(`CharacterMask`). 검색이 이름 바이트를 보기 전에 거른다.
    var charMask: [UInt32] = []
    /// 이름 바이트. 첫 바이트는 비워 둔다(빈 인덱스에서도 유효한 포인터를 얻기 위해).
    var bytes: [UInt8] = [0]

    var freeList: [ID] = []
    var roots: [ID] = []
    /// 루트를 뺀 살아 있는 항목 수.
    var liveCount = 0
    var garbageBytes = 0

    /// 항목 칸 수(지운 칸 포함). 검색은 0..<slotCount를 훑는다.
    var slotCount: Int { flags.count }

    func entryFlags(_ id: ID) -> EntryFlags {
        EntryFlags(rawValue: flags[Int(id)])
    }

    func isLive(_ id: ID) -> Bool {
        Int(id) < flags.count && flags[Int(id)] & EntryFlags.live.rawValue != 0
    }

    // MARK: - 칸 할당

    private func allocate() -> ID {
        if let reused = freeList.popLast() {
            return reused
        }
        let id = ID(flags.count)
        parent.append(Self.none)
        firstChild.append(Self.none)
        nextSibling.append(Self.none)
        nameOffset.append(0)
        nameLength.append(0)
        foldOffset.append(0)
        foldLength.append(0)
        size.append(0)
        allocated.append(0)
        subtreeAllocated.append(0)
        modified.append(0)
        flags.append(0)
        depth.append(0)
        charMask.append(0)
        return id
    }

    /// 이름과 접은 이름을 버퍼에 넣는다. `folded`가 nil이면 원래 이름을 같이 쓴다.
    func storeName(_ id: ID, name: UnsafeBufferPointer<UInt8>, folded: UnsafeBufferPointer<UInt8>?) {
        let index = Int(id)
        let nameCount = min(name.count, Int(UInt16.max))
        nameOffset[index] = UInt32(bytes.count)
        nameLength[index] = UInt16(nameCount)
        bytes.append(contentsOf: UnsafeBufferPointer(rebasing: name.prefix(nameCount)))
        if let folded {
            let foldCount = min(folded.count, Int(UInt16.max))
            foldOffset[index] = UInt32(bytes.count)
            foldLength[index] = UInt16(foldCount)
            bytes.append(contentsOf: UnsafeBufferPointer(rebasing: folded.prefix(foldCount)))
        } else {
            foldOffset[index] = nameOffset[index]
            foldLength[index] = nameLength[index]
        }
        let foldStart = Int(foldOffset[index])
        charMask[index] = bytes.withUnsafeBufferPointer {
            CharacterMask.of(UnsafeBufferPointer(rebasing: $0[foldStart..<foldStart + Int(foldLength[index])]))
        }
    }

    /// 이름을 접어서 저장한다.
    func storeName(_ id: ID, name: UnsafeBufferPointer<UInt8>) {
        var folded: [UInt8] = []
        if NameFolding.appendFolded(name, to: &folded) {
            folded.withUnsafeBufferPointer { storeName(id, name: name, folded: $0) }
        } else {
            storeName(id, name: name, folded: nil)
        }
    }

    func discardName(_ id: ID) {
        let index = Int(id)
        garbageBytes += Int(nameLength[index])
        if foldOffset[index] != nameOffset[index] {
            garbageBytes += Int(foldLength[index])
        }
    }

    // MARK: - 추가

    /// 루트를 추가한다. 이름 자리에 전체 경로를 담는다.
    func addRoot(path: String, modified date: Int64) -> ID {
        let id = allocate()
        var pathBytes = Array(path.utf8)
        pathBytes.withUnsafeMutableBufferPointer { storeName(id, name: UnsafeBufferPointer($0), folded: nil) }
        let index = Int(id)
        flags[index] = EntryFlags([.live, .directory, .root]).rawValue
        modified[index] = date
        roots.append(id)
        return id
    }

    /// `parentID` 아래에 항목 하나를 넣는다. 접기는 미리 해 둔 것을 받는다.
    @discardableResult
    func insert(
        parent parentID: ID,
        name: UnsafeBufferPointer<UInt8>,
        folded: UnsafeBufferPointer<UInt8>?,
        kind: EntryFlags,
        size fileSize: Int64,
        allocated allocatedSize: Int64,
        modified date: Int64
    ) -> ID {
        let id = allocate()
        let index = Int(id)
        storeName(id, name: name, folded: folded)
        size[index] = fileSize
        allocated[index] = allocatedSize
        modified[index] = date
        var entryFlags = kind.intersection([.directory, .symlink, .selfHidden])
        entryFlags.insert(.live)
        if kind.contains(.selfHidden) || self.entryFlags(parentID).contains(.hidden) {
            entryFlags.insert(.hidden)
        }
        flags[index] = entryFlags.rawValue
        subtreeAllocated[index] = ownAllocated(index)
        link(id, under: parentID)
        liveCount += 1
        return id
    }

    /// 목록 한 묶음을 `parentID` 아래에 넣고, 넣은 순서대로 ID를 돌려준다.
    @discardableResult
    func insert(_ listing: DirectoryListing, parent parentID: ID) -> [ID] {
        var ids: [ID] = []
        ids.reserveCapacity(listing.items.count)
        listing.bytes.withUnsafeBufferPointer { buffer in
            for item in listing.items {
                let name = UnsafeBufferPointer(rebasing: buffer[item.nameRange])
                let folded = item.foldRange.map { UnsafeBufferPointer(rebasing: buffer[$0]) }
                ids.append(insert(
                    parent: parentID, name: name, folded: folded,
                    kind: item.kind, size: item.size, allocated: item.allocated, modified: item.modified
                ))
            }
        }
        return ids
    }

    // MARK: - 연결

    /// `id`를 `parentID`의 첫 자식으로 연결하고 깊이를 맞춘다.
    func link(_ id: ID, under parentID: ID) {
        let index = Int(id)
        parent[index] = parentID
        nextSibling[index] = firstChild[Int(parentID)]
        firstChild[Int(parentID)] = id
        depth[index] = depth[Int(parentID)] == .max ? .max : depth[Int(parentID)] + 1
        addToAncestors(from: parentID, subtreeAllocated[index])
    }

    /// 부모의 자식 목록에서 뗀다. 형제 수만큼 걸린다.
    func unlink(_ id: ID) {
        let parentID = parent[Int(id)]
        guard parentID != Self.none else { return }
        addToAncestors(from: parentID, -subtreeAllocated[Int(id)])
        if firstChild[Int(parentID)] == id {
            firstChild[Int(parentID)] = nextSibling[Int(id)]
        } else {
            var previous = firstChild[Int(parentID)]
            while previous != Self.none {
                let next = nextSibling[Int(previous)]
                if next == id {
                    nextSibling[Int(previous)] = nextSibling[Int(id)]
                    break
                }
                previous = next
            }
        }
        nextSibling[Int(id)] = Self.none
        parent[Int(id)] = Self.none
    }

    // MARK: - 폴더 크기 합

    /// 자기 몫의 할당 크기. 폴더는 0, 파일은 할당 크기(음수는 0).
    func ownAllocated(_ index: Int) -> Int64 {
        flags[index] & EntryFlags.directory.rawValue != 0 ? 0 : max(allocated[index], 0)
    }

    /// `start`와 그 위 폴더들의 합에 `delta`를 더한다. 루트에서 멈춘다(루트는 다른 루트에 더하지 않는다).
    func addToAncestors(from start: ID, _ delta: Int64) {
        guard delta != 0 else { return }
        var current = start
        while current != Self.none {
            let index = Int(current)
            subtreeAllocated[index] &+= delta
            if flags[index] & EntryFlags.root.rawValue != 0 { break }
            current = parent[index]
        }
    }

    /// 모든 항목의 `subtreeAllocated`를 처음부터 센다(스냅숏을 읽었을 때). 연결이 고리를 이루면(깨진 파일) nil.
    ///
    /// 루트부터 앞쪽 순서(부모가 자식보다 먼저)로 늘어놓고, 거꾸로 돌며 자기 합을 부모에 더한다.
    /// 칸 번호 순서는 쓰지 않는다: 칸은 다시 쓰이고 항목은 옮겨지므로 부모가 자식보다 뒤 번호일 수 있다.
    func computeSubtreeTotals() -> [Int64]? {
        let none = Self.none
        let directory = EntryFlags.directory.rawValue
        let root = EntryFlags.root.rawValue
        let count = flags.count
        var totals = [Int64](repeating: 0, count: count)
        var order: [ID] = []
        order.reserveCapacity(count)
        var cyclic = false
        parent.withUnsafeBufferPointer { parent in
        firstChild.withUnsafeBufferPointer { firstChild in
        nextSibling.withUnsafeBufferPointer { nextSibling in
        allocated.withUnsafeBufferPointer { allocated in
        flags.withUnsafeBufferPointer { flags in
        totals.withUnsafeMutableBufferPointer { totals in
            var stack: [ID] = roots
            while let id = stack.popLast() {
                guard order.count < count else { cyclic = true; return }
                order.append(id)
                let index = Int(id)
                if flags[index] & directory == 0 {
                    totals[index] = max(allocated[index], 0)
                }
                var child = firstChild[index]
                while child != none {
                    guard stack.count + order.count <= count else { cyclic = true; return }
                    stack.append(child)
                    child = nextSibling[Int(child)]
                }
            }
            for id in order.reversed() {
                let index = Int(id)
                let up = parent[index]
                guard up != none, flags[index] & root == 0 else { continue }
                totals[Int(up)] &+= totals[index]
            }
        }}}}}}
        return cyclic ? nil : totals
    }

    func children(of id: ID) -> [ID] {
        var result: [ID] = []
        var child = firstChild[Int(id)]
        while child != Self.none {
            result.append(child)
            child = nextSibling[Int(child)]
        }
        return result
    }
}
