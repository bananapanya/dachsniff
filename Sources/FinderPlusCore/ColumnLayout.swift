import Foundation

/// 목록에 표시할 수 있는 컬럼.
public enum ListColumn: String, Codable, CaseIterable {
    case name, modified, created, size, kind

    public var title: String {
        switch self {
        case .name: return "이름"
        case .modified: return "수정일"
        case .created: return "생성일"
        case .size: return "크기"
        case .kind: return "종류"
        }
    }

    /// 이 컬럼으로 정렬할 때 쓰는 키.
    public var sortKey: SortKey {
        switch self {
        case .name: return .name
        case .modified: return .modified
        case .created: return .created
        case .size: return .size
        case .kind: return .kind
        }
    }

    public var defaultWidth: Double {
        switch self {
        case .name: return 420
        case .modified, .created: return 170
        case .size: return 90
        case .kind: return 160
        }
    }

    public var minWidth: Double {
        self == .name ? 120 : 60
    }

    /// 이름 컬럼은 항상 보이며 맨 앞에 고정된다.
    public var isRequired: Bool { self == .name }
}

/// 목록 컬럼 구성: 보이는 컬럼의 순서와 너비, 현재 정렬.
///
/// 불변식: 이름 컬럼이 맨 앞에 정확히 하나 있고, 컬럼은 중복되지 않으며,
/// 정렬 키는 보이는 컬럼의 것이다. 생성·변경·디코딩 모든 경로가 이를 지킨다.
public struct ColumnLayout: Equatable {
    public struct Entry: Equatable, Codable {
        public var column: ListColumn
        public var width: Double

        public init(_ column: ListColumn, width: Double? = nil) {
            self.column = column
            self.width = width ?? column.defaultWidth
        }
    }

    public private(set) var entries: [Entry]
    public private(set) var sortKey: SortKey
    public private(set) var sortAscending: Bool

    public static let standard = ColumnLayout(
        entries: [.name, .modified, .size, .kind].map { Entry($0) },
        sortKey: .name,
        sortAscending: true
    )

    /// 잘못된 값은 고쳐서 받는다(이름 컬럼 복원, 중복 제거, 너비 보정, 정렬 키 보정).
    public init(entries: [Entry], sortKey: SortKey = .name, sortAscending: Bool = true) {
        var seen = Set<ListColumn>()
        var repaired = entries.compactMap { entry -> Entry? in
            guard seen.insert(entry.column).inserted else { return nil }
            return Entry(entry.column, width: Self.validWidth(entry.width, for: entry.column))
        }
        // 이름 컬럼은 항상 맨 앞. 없으면 기본 너비로 복원한다.
        let name = repaired.first(where: { $0.column == .name }) ?? Entry(.name)
        repaired.removeAll { $0.column == .name }
        repaired.insert(name, at: 0)

        self.entries = repaired
        if repaired.contains(where: { $0.column.sortKey == sortKey }) {
            self.sortKey = sortKey
            self.sortAscending = sortAscending
        } else {
            self.sortKey = .name
            self.sortAscending = true
        }
    }

    // MARK: - 조회

    /// 보이는 컬럼, 표시 순서대로.
    public var columns: [ListColumn] { entries.map(\.column) }

    public func isVisible(_ column: ListColumn) -> Bool {
        entries.contains { $0.column == column }
    }

    public func width(of column: ListColumn) -> Double {
        entries.first { $0.column == column }?.width ?? column.defaultWidth
    }

    // MARK: - 변경

    /// 컬럼 표시를 켜고 끈다. 켜면 맨 뒤에 기본 너비로 붙는다. 이름 컬럼은 바뀌지 않는다.
    /// 정렬 기준 컬럼을 끄면 정렬은 이름 오름차순으로 돌아간다.
    public mutating func toggle(_ column: ListColumn) {
        guard !column.isRequired else { return }
        if isVisible(column) {
            entries.removeAll { $0.column == column }
            if sortKey == column.sortKey {
                sortKey = .name
                sortAscending = true
            }
        } else {
            entries.append(Entry(column))
        }
    }

    /// 컬럼을 `index` 위치로 옮긴다(옮긴 뒤 배열 기준). 이름 컬럼은 옮길 수 없고, 맨 앞 자리는 늘 이름 컬럼이다.
    public mutating func move(_ column: ListColumn, to index: Int) {
        guard !column.isRequired, let from = entries.firstIndex(where: { $0.column == column }) else { return }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: min(max(index, 1), entries.count))
    }

    /// 보이지 않는 컬럼이면 무시한다. 최소 너비보다 작거나 유한하지 않은 값은 보정한다.
    public mutating func setWidth(_ width: Double, for column: ListColumn) {
        guard let index = entries.firstIndex(where: { $0.column == column }) else { return }
        entries[index].width = Self.validWidth(width, for: column)
    }

    /// 보이지 않는 컬럼의 키로는 정렬할 수 없어 무시한다.
    public mutating func setSort(_ key: SortKey, ascending: Bool) {
        guard entries.contains(where: { $0.column.sortKey == key }) else { return }
        sortKey = key
        sortAscending = ascending
    }

    private static func validWidth(_ width: Double, for column: ListColumn) -> Double {
        width.isFinite && width >= column.minWidth ? width : column.defaultWidth
    }
}

// MARK: - Codable

extension ColumnLayout: Codable {
    private enum CodingKeys: String, CodingKey {
        case entries, sortKey, sortAscending
    }

    /// 항목 하나가 깨져도 디코딩 전체가 실패하지 않게 하는 수용용 타입.
    /// 알 수 없는 컬럼 이름이나 형식이 다른 항목은 `column`이 nil이 된다.
    private struct LossyEntry: Decodable {
        let column: ListColumn?
        let width: Double?

        private enum Keys: String, CodingKey {
            case column, width
        }

        init(from decoder: Decoder) throws {
            let container = try? decoder.container(keyedBy: Keys.self)
            let name = try? container?.decode(String.self, forKey: .column)
            column = name.flatMap(ListColumn.init(rawValue:))
            width = try? container?.decode(Double.self, forKey: .width)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decode([LossyEntry].self, forKey: .entries)) ?? []
        let entries = raw.compactMap { item in
            item.column.map { Entry($0, width: item.width) }
        }
        // 컬럼 목록이 통째로 없거나 쓸 수 없으면 기본 구성을 쓴다.
        guard !entries.isEmpty else {
            self = .standard
            return
        }
        let key = (try? container.decode(String.self, forKey: .sortKey)).flatMap(SortKey.init(rawValue:))
        let ascending = try? container.decode(Bool.self, forKey: .sortAscending)
        self.init(entries: entries, sortKey: key ?? .name, sortAscending: ascending ?? true)
    }
}
