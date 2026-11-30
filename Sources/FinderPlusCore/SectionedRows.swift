import Foundation

/// 목록 보기의 줄: 그룹으로 묶으면 구간마다 머리글 줄을 넣는다("그룹" 보기 옵션).
///
/// 묶지 않으면(`ItemGrouper`가 제목 없는 구간 하나를 돌려준다) 머리글이 없고 줄 번호가 곧 항목 번호다.
public struct SectionedRows {
    public enum Row: Equatable {
        case header(ItemSection)
        case item(FileItem)
    }

    public private(set) var rows: [Row] = []
    /// 표시 순서대로의 항목(머리글 제외).
    public private(set) var items: [FileItem] = []
    private var rowByKey: [String: Int] = [:]

    public init() {}

    /// 제목이 있는 구간에만 머리글 줄을 넣는다.
    public init(sections: [ItemSection]) {
        for section in sections {
            if !section.title.isEmpty { rows.append(.header(section)) }
            for item in section.items {
                rowByKey[ItemListDiff.key(for: item.url)] = rows.count
                rows.append(.item(item))
                items.append(item)
            }
        }
    }

    public var count: Int { rows.count }

    /// 그 줄의 항목. 머리글이나 범위 밖이면 nil.
    public func item(at row: Int) -> FileItem? {
        guard rows.indices.contains(row), case .item(let item) = rows[row] else { return nil }
        return item
    }

    public func header(at row: Int) -> ItemSection? {
        guard rows.indices.contains(row), case .header(let section) = rows[row] else { return nil }
        return section
    }

    public func row(of url: URL) -> Int? {
        rowByKey[ItemListDiff.key(for: url)]
    }

    /// 줄마다의 비교용 키(머리글은 구간 id). `RowChanges`로 줄 단위 갱신을 계산하는 데 쓴다.
    public var rowKeys: [String] {
        rows.map { row in
            switch row {
            case .header(let section): return "\u{0}section:" + section.id
            case .item(let item): return ItemListDiff.key(for: item.url)
            }
        }
    }
}
