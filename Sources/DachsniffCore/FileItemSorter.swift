import Foundation

public enum SortKey: String, Codable {
    case name, modified, created, size, kind
}

/// 목록 정렬. 폴더를 항상 먼저 두고, 같은 값이면 이름순으로 둔다.
public enum FileItemSorter {
    public static func sorted(_ items: [FileItem], by key: SortKey, ascending: Bool) -> [FileItem] {
        items.sorted { lhs, rhs in
            if lhs.isBrowsable != rhs.isBrowsable { return lhs.isBrowsable }

            let order = compare(lhs, rhs, by: key)
            if order == .orderedSame {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    private static func compare(_ lhs: FileItem, _ rhs: FileItem, by key: SortKey) -> ComparisonResult {
        switch key {
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name)
        case .modified:
            return order(lhs.modifiedAt ?? .distantPast, rhs.modifiedAt ?? .distantPast)
        case .created:
            return order(lhs.createdAt ?? .distantPast, rhs.createdAt ?? .distantPast)
        case .size:
            return order(lhs.size ?? -1, rhs.size ?? -1)
        case .kind:
            return (lhs.kind ?? "").localizedStandardCompare(rhs.kind ?? "")
        }
    }

    private static func order<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if lhs > rhs { return .orderedDescending }
        return .orderedSame
    }
}
