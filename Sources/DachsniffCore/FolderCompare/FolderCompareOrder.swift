import Foundation

/// 비교 결과에서 골라 볼 항목.
public enum FolderCompareFilter: Int, CaseIterable {
    case all, onlyLeft, onlyRight
    /// 양쪽에 다 있지만 서로 다른 항목.
    case different

    public func includes(_ row: FolderCompareRow) -> Bool {
        switch (self, row.status) {
        case (.all, _), (.onlyLeft, .only(.left)), (.onlyRight, .only(.right)): return true
        case (.different, .contentsDiffer), (.different, .datesDiffer), (.different, .kindsDiffer): return true
        default: return false
        }
    }
}

/// 비교 결과의 정렬. 기본은 폴더마다 이름순이다.
public struct FolderCompareSort: Equatable {
    public enum Key: String, CaseIterable {
        case path, leftSize, leftDate, status, rightSize, rightDate
    }

    public var key: Key
    public var ascending: Bool

    public init(key: Key = .path, ascending: Bool = true) {
        self.key = key
        self.ascending = ascending
    }

    /// 없는 쪽의 값은 nil이고, 방향과 상관없이 끝에 둔다.
    fileprivate func value(of row: FolderCompareRow) -> Int64? {
        switch key {
        case .path: return Int64(row.id)
        case .leftSize: return row.items.left?.size
        case .leftDate: return row.items.left?.modified
        case .rightSize: return row.items.right?.size
        case .rightDate: return row.items.right?.modified
        case .status:
            switch row.status {
            case .only(.left): return 0
            case .only(.right): return 1
            case .contentsDiffer: return 2
            case .datesDiffer: return 3
            case .kindsDiffer: return 4
            }
        }
    }
}

extension FolderComparison {
    /// 화면에 보일 줄. 값이 같으면 이름순이다.
    public func rows(_ filter: FolderCompareFilter, sortedBy sort: FolderCompareSort) -> [FolderCompareRow] {
        let shown = filter == .all ? rows : rows.filter(filter.includes)
        // 줄은 늘 이름순으로 들어 있다.
        if sort.key == .path { return sort.ascending ? shown : shown.reversed() }
        let values = shown.map(sort.value)
        return shown.indices.sorted { first, second in
            switch (values[first], values[second]) {
            case let (a?, b?) where a != b: return (a < b) == sort.ascending
            case (_?, nil): return true
            case (nil, _?): return false
            default: return first < second
            }
        }.map { shown[$0] }
    }

    public func count(_ filter: FolderCompareFilter) -> Int {
        filter == .all ? rows.count : rows.reduce(0) { filter.includes($1) ? $0 + 1 : $0 }
    }
}
