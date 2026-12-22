import Foundation

/// 폴더를 보여주는 방식.
public enum ViewMode: String, Codable, CaseIterable, Sendable {
    case list, icon, column, gallery

    public var title: String {
        switch self {
        case .list: return "목록"
        case .icon: return "아이콘"
        case .column: return "컬럼"
        case .gallery: return "갤러리"
        }
    }
}

/// 항목을 묶는 기준.
public enum Grouping: String, Codable, CaseIterable, Sendable {
    case none, kind, modified, created, size

    public var title: String {
        switch self {
        case .none: return "없음"
        case .kind: return "종류"
        case .modified: return "수정일"
        case .created: return "생성일"
        case .size: return "크기"
        }
    }
}

/// 폴더 하나를 어떻게 보여줄지에 대한 설정. 기본값은 Finder의 기본 보기를 따른다.
///
/// `sortKey`/`sortAscending`이 모든 보기 방식의 정렬 기준이다(아이콘·갤러리에는 컬럼 헤더가 없어
/// 보이지 않는 컬럼의 키로도 정렬할 수 있어야 하기 때문). `listColumns`가 가진 정렬 표시는
/// `setSort`가 그 컬럼이 보일 때 함께 맞춘다.
public struct ViewSettings: Equatable {
    public static let iconSizeRange: ClosedRange<Double> = 16...512
    public static let textSizeRange: ClosedRange<Int> = 10...16
    public static let defaultIconSize: Double = 64
    public static let defaultTextSize = 12

    public var mode: ViewMode
    public var listColumns: ColumnLayout
    public var sortKey: SortKey
    public var sortAscending: Bool
    public var grouping: Grouping
    public var iconSize: Double { didSet { iconSize = Self.clampedIconSize(iconSize) } }
    public var textSize: Int { didSet { textSize = Self.clampedTextSize(textSize) } }
    public var showsPreview: Bool

    public static let standard = ViewSettings()

    /// 범위를 벗어난 크기는 가까운 끝값으로 보정한다.
    public init(
        mode: ViewMode = .list,
        listColumns: ColumnLayout = .standard,
        sortKey: SortKey = .name,
        sortAscending: Bool = true,
        grouping: Grouping = .none,
        iconSize: Double = ViewSettings.defaultIconSize,
        textSize: Int = ViewSettings.defaultTextSize,
        showsPreview: Bool = false
    ) {
        self.mode = mode
        self.listColumns = listColumns
        self.sortKey = sortKey
        self.sortAscending = sortAscending
        self.grouping = grouping
        self.iconSize = Self.clampedIconSize(iconSize)
        self.textSize = Self.clampedTextSize(textSize)
        self.showsPreview = showsPreview
    }

    /// 정렬을 바꾼다. 목록 컬럼 헤더의 정렬 표시도, 그 컬럼이 보일 때 함께 바뀐다.
    public mutating func setSort(_ key: SortKey, ascending: Bool) {
        sortKey = key
        sortAscending = ascending
        listColumns.setSort(key, ascending: ascending)
    }

    private static func clampedIconSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultIconSize }
        return min(max(value, iconSizeRange.lowerBound), iconSizeRange.upperBound)
    }

    private static func clampedTextSize(_ value: Int) -> Int {
        min(max(value, textSizeRange.lowerBound), textSizeRange.upperBound)
    }
}

// MARK: - Codable

extension ViewSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case mode, listColumns, sortKey, sortAscending, grouping, iconSize, textSize, showsPreview
    }

    /// 필드마다 따로 읽고, 없거나 알 수 없는 값(이후 버전이 추가한 보기 방식 등)은 기본값을 쓴다.
    /// 저장 파일이 일부 깨져도 폴더 설정 전체를 잃지 않게 하기 위해서다.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys) -> T? { try? container.decode(T.self, forKey: key) }

        self.init(
            mode: value(.mode) ?? .list,
            listColumns: value(.listColumns) ?? .standard,
            sortKey: value(.sortKey) ?? .name,
            sortAscending: value(.sortAscending) ?? true,
            grouping: value(.grouping) ?? .none,
            iconSize: value(.iconSize) ?? Self.defaultIconSize,
            textSize: value(.textSize) ?? Self.defaultTextSize,
            showsPreview: value(.showsPreview) ?? false
        )
    }
}
