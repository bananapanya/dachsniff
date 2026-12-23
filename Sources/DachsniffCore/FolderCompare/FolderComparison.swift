import Foundation

public enum FolderCompareSide: CaseIterable, Equatable {
    case left, right

    public var other: FolderCompareSide { self == .left ? .right : .left }
}

/// 왼쪽과 오른쪽의 값 한 쌍.
public struct BothSides<Value> {
    public var left: Value
    public var right: Value

    public init(left: Value, right: Value) {
        self.left = left
        self.right = right
    }

    public subscript(side: FolderCompareSide) -> Value {
        get { side == .left ? left : right }
        set { if side == .left { left = newValue } else { right = newValue } }
    }

    public func map<Other>(_ transform: (Value) throws -> Other) rethrows -> BothSides<Other> {
        BothSides<Other>(left: try transform(left), right: try transform(right))
    }
}

extension BothSides: Equatable where Value: Equatable {}
extension BothSides: Hashable where Value: Hashable {}

/// 두 폴더를 비교해 찾은, 서로 다른 항목 하나.
/// 한쪽에만 있는 폴더와 패키지(앱, 사진 보관함 등)는 안을 펼치지 않고 한 줄로 합친다.
public struct FolderCompareRow: Equatable, Identifiable {
    public enum Status: Equatable {
        /// 이쪽에만 있다.
        case only(FolderCompareSide)
        case contentsDiffer
        /// 크기는 같고 수정일이 다르다. 내용을 아직 비교하지 않았거나 읽을 수 없다.
        case datesDiffer
        /// 한쪽은 파일인데 다른 쪽은 폴더나 링크다. 대치하면 폴더째 사라질 수 있어 복사하지 않는다.
        case kindsDiffer
    }

    /// 결과 안에서 겹치지 않는 번호. 순서는 뜻하지 않는다(내용을 읽다 찾은 줄은 뒤의 번호를 받는다).
    public let id: Int
    public var status: Status
    /// 비교한 폴더에서의 상대 경로. 대소문자나 한글 정규화가 양쪽에서 다를 수 있어 따로 둔다. 없는 쪽은 놓일 자리다.
    public let paths: BothSides<String>
    public let items: BothSides<SeenItem?>
    /// 크기와 수정일이 같은데 내용이 다른 파일이거나, 그런 파일이 든 패키지인지. 한쪽이 손상됐을 수 있고, 어느 쪽인지는 알 수 없다.
    public internal(set) var mayBeDamaged = false

    public init(id: Int, status: Status, paths: BothSides<String>, items: BothSides<SeenItem?>) {
        self.id = id
        self.status = status
        self.paths = paths
        self.items = items
    }

    /// 화면에 보일 상대 경로.
    public var path: String { items.left == nil ? paths.right : paths.left }

    /// 양쪽에 다 있을 때 더 나중에 바뀐 쪽. 한쪽에만 있거나, 볼륨이 날짜를 적는 방식의 차이(2초)보다 가까우면 nil.
    /// 손상됐을 수 있으면 날짜로 고를 수 없으므로 nil이다. 손상된 패키지가 온전한 것을 대치하지 않게 한다.
    /// 파일과 폴더의 날짜는 뜻이 달라 견주지 않는다.
    public var newerSide: FolderCompareSide? {
        guard !mayBeDamaged, status != .kindsDiffer, let left = items.left, let right = items.right else { return nil }
        // 파일이 없는 패키지의 날짜는 폴더를 만든 때일 뿐이다(복사하다 만 백업).
        if (left.fileCount == 0) != (right.fileCount == 0) { return left.fileCount == 0 ? .right : .left }
        guard abs(left.modified - right.modified) > 2 else { return nil }
        return left.modified > right.modified ? .left : .right
    }
}

/// 비교 결과.
public struct FolderComparison: Equatable {
    /// 읽지 못한 폴더. 그 안은 비교하지 않았다.
    public struct Unread: Equatable {
        public let side: FolderCompareSide
        public let path: String
    }

    /// 내용까지 비교하기로 했을 때 어디까지 읽었는지.
    public struct ContentCheck: Equatable {
        static let unreadLimit = 100

        /// 내용을 비교할 항목 수. 패키지는 하나로 센다.
        public let totalCount: Int
        /// 지금까지 살펴본 수. 읽지 못했거나 그사이 바뀐 것도 넣는다.
        public internal(set) var checkedCount = 0
        /// 읽지 못해 같은지 모르는 항목. 앞의 일부만 담고 전체 수는 `unreadCount`다.
        public internal(set) var unread: [String] = []
        public internal(set) var unreadCount = 0
        /// 목록을 만든 뒤 바뀌어, 다르더라도 손상인지 고친 것인지 모르는 항목 수.
        public internal(set) var changedCount = 0

        init(totalCount: Int) { self.totalCount = totalCount }
    }

    /// 사용자가 고른 폴더 그대로(링크를 풀지 않은 경로).
    public let roots: BothSides<URL>
    /// 서로 다른 항목. 폴더마다 이름순.
    public internal(set) var rows: [FolderCompareRow]
    /// 양쪽에서 살펴본 항목 수의 합.
    public let examinedCount: Int
    /// 앞의 일부만 담는다. 전체 수는 `unreadCount`.
    public let unread: [Unread]
    public let unreadCount: Int
    /// 안에 다른 디스크가 연결돼 있어 건너뛴 폴더 수.
    public let skippedVolumeCount: Int
    /// 내용까지 비교하기로 했으면 그 진행 정도. 아니면 nil.
    public internal(set) var contentCheck: ContentCheck?
    /// 내용을 비교해야 같은지 알 수 있는 파일들. 줄 번호로 찾는다(패키지면 안의 파일 여럿).
    var pendingContents: [Int: [PendingContent]]
    /// 크기와 수정일은 같지만 내용까지 비교할 항목. 다르다고 밝혀지면 `firstUncheckedID`부터 센 번호로 줄이 된다.
    private(set) var unchecked: UncheckedItems
    let firstUncheckedID: Int

    /// 비교한 뒤에 내용을 읽어 볼 것이 있는지.
    public var needsContentCheck: Bool { !pendingContents.isEmpty || unchecked.count > 0 }

    /// `row`의 항목이 있는(없으면 놓일) 자리.
    public func url(of row: FolderCompareRow, on side: FolderCompareSide) -> URL {
        // 폴더인지 알려 주지 않으면 URL이 항목마다 디스크를 확인한다.
        let isFolder = (row.items[side] ?? row.items[side.other])?.kind == .folder
        return roots[side].appendingPathComponent(row.paths[side], isDirectory: isFolder)
    }

    public mutating func removeRows(_ ids: Set<Int>) {
        rows.removeAll { ids.contains($0.id) }
        for id in ids { pendingContents[id] = nil }
    }

    /// 내용을 비교한 결과를 반영한다. 같으면 줄을 없애고, 같아 보이던 것이 다르면 줄을 만든다.
    /// - Returns: 줄이 바뀌었는지.
    @discardableResult
    public mutating func apply(_ results: [Int: FolderContentMatch]) -> Bool {
        var same: Set<Int> = [], changed = false
        for index in rows.indices {
            let id = rows[index].id
            guard let result = results[id], pendingContents.removeValue(forKey: id) != nil else { continue }
            note(result, at: rows[index].path)
            switch result {
            case .same:
                // 목록만 보고도 다르다고 안 패키지는 나머지 파일이 같아도 다르다.
                if rows[index].status == .datesDiffer { same.insert(id) }
            case .different, .damaged:
                rows[index].status = .contentsDiffer
                rows[index].mayBeDamaged = result == .damaged
                changed = true
            case .changed, .unknown: break
            }
        }
        if applyUnchecked(results) { changed = true }
        if !same.isEmpty { removeRows(same) }
        return changed || !same.isEmpty
    }

    private mutating func applyUnchecked(_ results: [Int: FolderContentMatch]) -> Bool {
        var found: [FolderCompareRow] = []
        for (id, match) in results where id >= firstUncheckedID && id < firstUncheckedID + unchecked.count {
            let index = id - firstUncheckedID
            // 안을 다 읽지 못한 패키지는 읽은 파일이 같아도 같다고 하지 않는다.
            note(match == .same && unchecked.isIncomplete(at: index) ? .unknown : match, at: unchecked.path(at: index))
            if match == .different || match == .damaged {
                var row = unchecked.row(at: index, id: id)
                row.mayBeDamaged = match == .damaged
                found.append(row)
            }
        }
        guard !found.isEmpty else { return false }
        let all = rows + found
        rows = FolderCompareOutcome.order(all.map(\.paths.left)).map { all[$0] }
        return true
    }

    private mutating func note(_ match: FolderContentMatch, at path: String) {
        guard contentCheck != nil else { return }
        contentCheck?.checkedCount += 1
        if match == .changed { contentCheck?.changedCount += 1 }
        guard match == .unknown else { return }
        contentCheck?.unreadCount += 1
        if contentCheck?.unread.count ?? 0 < ContentCheck.unreadLimit { contentCheck?.unread.append(path) }
    }

    /// 내용을 더 읽지 않을 때 부른다. 읽으려고 담아 둔 경로가 파일 백만 개면 수백 MB다.
    public mutating func releaseUnchecked() {
        unchecked = UncheckedItems()
    }
}
