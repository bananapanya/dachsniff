import Foundation

/// 목록 보기의 줄: 그룹으로 묶으면 구간마다 머리글 줄을 넣는다("그룹" 보기 옵션).
///
/// 그룹으로 묶지 않으면 머리글이 없다. 펼친 하위 항목은 부모 바로 뒤에 둔다.
public struct SectionedRows {
    public enum Row: Equatable {
        case header(ItemSection)
        case item(FileItem)
    }

    public private(set) var rows: [Row] = []
    /// 표시 순서대로의 항목(머리글 제외).
    public private(set) var items: [FileItem] = []
    private var levels: [Int: Int] = [:]
    private var rowByKey: [String: Int] = [:]

    public init() {}

    /// 제목이 있는 구간에만 머리글 줄을 넣는다.
    public init(sections: [ItemSection], children: (FileItem) -> [FileItem] = { _ in [] }) {
        for section in sections {
            if !section.title.isEmpty { rows.append(.header(section)) }
            append(section.items, depth: 0, children: children)
        }
    }

    private mutating func append(_ entries: [FileItem], depth: Int, children: (FileItem) -> [FileItem]) {
        for item in entries {
            let key = ItemListDiff.key(for: item.url)
            guard rowByKey[key] == nil else { continue }
            rowByKey[key] = rows.count
            if depth > 0 { levels[rows.count] = depth }
            rows.append(.item(item))
            items.append(item)
            if item.isBrowsable { append(children(item), depth: depth + 1, children: children) }
        }
    }

    public func depth(of url: URL) -> Int {
        row(of: url).flatMap { levels[$0] } ?? 0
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

    /// 그룹 머리글이 없고 정렬 순서가 그대로일 때만 쓴다. 항목 위치와 트리 깊이는 바꾸지 않는다.
    public mutating func updateFolderSizes(_ updates: [FileItem]) -> IndexSet? {
        guard items.count == rows.count else { return nil }
        var indices = IndexSet()
        for item in updates where item.isDirectory {
            guard let index = row(of: item.url), items[index].isDirectory,
                  items[index].size != item.size else { continue }
            let updated = items[index].with(size: item.size)
            items[index] = updated
            rows[index] = .item(updated)
            indices.insert(index)
        }
        return indices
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
