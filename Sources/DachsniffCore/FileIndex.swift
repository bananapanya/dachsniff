import Foundation

/// 색인한 볼륨의 모든 파일·폴더 이름을 담는 인메모리 인덱스. 수백만 항목을 염두에 둔 압축 저장이다.
///
/// 스레드 안전하다. 검색은 동시에 여러 개 돌 수 있고, 변경은 읽기와 겹치지 않게 잠금 안에서 한다.
/// `EntryID`는 항목이 지워지면 다른 항목에 다시 쓰일 수 있다. 오래 들고 있을 값은 경로다.
public final class FileIndex {
    public typealias EntryID = UInt32

    /// 항목 하나의 스냅샷.
    public struct Entry: Equatable {
        public let id: EntryID
        /// 루트면 nil.
        public let parentID: EntryID?
        /// 루트면 전체 경로.
        public let name: String
        public let isDirectory: Bool
        public let isSymlink: Bool
        /// 자신이나 상위 폴더 중 하나가 숨김이다.
        public let isHidden: Bool
        public let isRoot: Bool
        /// 논리 크기(바이트). 폴더는 0.
        public let size: Int64
        /// 디스크에서 차지하는 크기(바이트). 성긴 파일·압축 파일은 `size`보다 작다. 폴더는 0.
        public let allocatedSize: Int64
        public let modificationDate: Date
    }

    let lock = ReadWriteLock()
    let store: IndexStore
    private(set) var changeCounter = 0

    public init() {
        store = IndexStore()
    }

    init(store: IndexStore) {
        self.store = store
    }

    // MARK: - 잠금

    func read<T>(_ body: (IndexStore) throws -> T) rethrows -> T {
        try lock.read { try body(store) }
    }

    /// 기다리지 않고 읽는다. 색인을 고치는 중이거나 고치려고 기다리는 중이면 nil.
    func tryRead<T>(_ body: (IndexStore) throws -> T) rethrows -> T? {
        try lock.tryRead { try body(store) }
    }

    func write<T>(_ body: (IndexStore) throws -> T) rethrows -> T {
        try lock.write {
            changeCounter &+= 1
            return try body(store)
        }
    }

    /// 디스크와 대조만 한 경우에는 화면 갱신이나 스냅샷 저장을 예약하지 않는다.
    func writeIfChanged<T>(_ body: (IndexStore, inout Bool) -> T) -> T {
        lock.write {
            var changed = false
            let result = body(store, &changed)
            if changed { changeCounter &+= 1 }
            return result
        }
    }

    // MARK: - 조회

    /// 루트를 뺀 항목 수.
    public var count: Int { read { $0.liveCount } }

    /// 변경할 때마다 늘어난다. 보여 주는 결과가 낡았는지 판단하는 데 쓴다.
    public var changeCount: Int { lock.read { changeCounter } }

    public var rootPaths: [String] { read { store in store.roots.map { store.name(of: $0) } } }

    /// 배열과 이름 버퍼가 차지하는 대략의 바이트 수.
    public var memoryUsage: Int { read { $0.memoryFootprint } }

    public func lookup(path: String) -> EntryID? {
        read { $0.lookup(path: path) }
    }

    public func path(of id: EntryID) -> String? {
        read { $0.isLive(id) ? $0.path(of: id) : nil }
    }

    public func entry(_ id: EntryID) -> Entry? {
        read { store in store.isLive(id) ? Self.makeEntry(store, id) : nil }
    }

    public func children(of id: EntryID) -> [EntryID] {
        read { $0.isLive(id) ? $0.children(of: id) : [] }
    }

    static func makeEntry(_ store: IndexStore, _ id: EntryID) -> Entry {
        let flags = store.entryFlags(id)
        let index = Int(id)
        let parentID = store.parent[index]
        return Entry(
            id: id,
            parentID: parentID == IndexStore.none ? nil : parentID,
            name: store.name(of: id),
            isDirectory: flags.contains(.directory),
            isSymlink: flags.contains(.symlink),
            isHidden: flags.contains(.hidden),
            isRoot: flags.contains(.root),
            size: store.size[index],
            allocatedSize: store.allocated[index],
            modificationDate: Date(timeIntervalSince1970: TimeInterval(store.modified[index]))
        )
    }

    // MARK: - 변경

    /// 색인 루트를 추가한다. 같은 경로의 루트가 있으면 그 ID를 돌려준다.
    /// 경로는 FSEvents가 보고하는 형태(심볼릭 링크가 풀린 실제 경로)여야 한다.
    @discardableResult
    public func addRoot(path: String, modificationDate: Date = Date(timeIntervalSince1970: 0)) -> EntryID {
        let path = CanonicalPath.trimmed(path)
        return write { store in
            if let existing = store.roots.first(where: { store.name(of: $0) == path }) {
                return existing
            }
            return store.addRoot(path: path, modified: Int64(modificationDate.timeIntervalSince1970))
        }
    }

    /// `parent` 아래에 항목을 넣는다. 부모가 없거나 폴더가 아니면 nil.
    /// `allocatedSize`(디스크에서 차지하는 크기)가 nil이면 `size`와 같다고 본다.
    @discardableResult
    public func insert(
        name: String,
        under parent: EntryID,
        isDirectory: Bool,
        isSymlink: Bool = false,
        size: Int64 = 0,
        allocatedSize: Int64? = nil,
        modificationDate: Date = Date(timeIntervalSince1970: 0)
    ) -> EntryID? {
        var listing = DirectoryListing()
        var kind: EntryFlags = isDirectory ? .directory : []
        if isSymlink { kind.insert(.symlink) }
        listing.append(
            name: name, kind: kind, size: size, allocated: allocatedSize,
            modified: Int64(modificationDate.timeIntervalSince1970)
        )
        return write { store in
            guard store.isLive(parent), store.entryFlags(parent).contains(.directory) else { return nil }
            return store.insert(listing, parent: parent).first
        }
    }

    /// 항목과 그 아래 전체를 지운다. 루트도 지울 수 있다.
    public func remove(_ id: EntryID) {
        write { $0.removeSubtree(id) }
    }

    /// 다른 폴더 아래로 옮긴다. `newName`이 있으면 이름도 바꾼다. 자기 아래로는 옮기지 않는다.
    public func move(_ id: EntryID, to newParent: EntryID, newName: String? = nil) {
        let nameBytes = newName.map { Array($0.utf8) }
        write { store in
            guard store.isLive(newParent), store.entryFlags(newParent).contains(.directory) else { return }
            if let nameBytes {
                nameBytes.withUnsafeBufferPointer { store.move(id, to: newParent, name: $0) }
            } else {
                store.move(id, to: newParent, name: nil)
            }
        }
    }

    public func rename(_ id: EntryID, to newName: String) {
        let nameBytes = Array(newName.utf8)
        write { store in
            nameBytes.withUnsafeBufferPointer { store.rename(id, to: $0) }
        }
    }

    /// `allocatedSize`가 nil이면 `size`와 같다고 본다.
    public func updateAttributes(_ id: EntryID, size: Int64, allocatedSize: Int64? = nil, modificationDate: Date) {
        write { store in
            guard store.isLive(id) else { return }
            let kind = store.entryFlags(id)
            store.setAttributes(
                id, kind: kind, size: size, allocated: allocatedSize ?? size,
                modified: Int64(modificationDate.timeIntervalSince1970)
            )
        }
    }

    /// 이름을 바꾸거나 지워서 버려진 바이트 수.
    public var garbageBytes: Int { read { $0.garbageBytes } }

    /// 버려진 이름 바이트와 배열의 여유 용량을 회수한다. ID는 바뀌지 않는다. 쓰기 잠금 동안 항목 수에 비례해 걸린다.
    public func compact() {
        write { $0.compact() }
    }
}
