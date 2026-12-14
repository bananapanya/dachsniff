import AppKit
import DachsniffCore

extension FileListViewController {
    var positionScrollView: NSScrollView? { tableView.enclosingScrollView }

    var selectionForHistory: [URL] {
        guard tableView.numberOfSelectedRows <= NavigationHistory.Position.selectionLimit else { return [] }
        return selectedItems.map(\.url)
    }

    func invertSelection() {
        var result = IndexSet(integersIn: 0..<rows.count)
        result.subtract(tableView.selectedRowIndexes)
        if viewSettings.grouping != .none {
            for row in 0..<rows.count where rows.header(at: row) != nil { result.remove(row) }
        }
        tableView.selectRowIndexes(result, byExtendingSelection: false)
    }

    func clearSelection() { tableView.deselectAll(nil) }
}

extension FileCollectionController {
    var positionScrollView: NSScrollView? { scrollView }

    var selectionForHistory: [URL] {
        guard collectionView.selectionIndexPaths.count <= NavigationHistory.Position.selectionLimit else { return [] }
        return selectedItems.map(\.url)
    }

    func invertSelection() {
        let old = collectionView.selectionIndexPaths
        var next = Set<IndexPath>()
        var first: IndexPath?
        for path in displayOrder where !old.contains(path) {
            if first == nil { first = path }
            next.insert(path)
        }
        setSelection(next, cursor: first, scroll: false)
    }

    func clearSelection() { setSelection([], cursor: nil, scroll: false) }
}

extension ColumnViewController {
    var positionScrollView: NSScrollView? { columns.last?.tableView.enclosingScrollView }

    var selectionForHistory: [URL] {
        guard let column = columns.last, column.tableView.numberOfSelectedRows <= NavigationHistory.Position.selectionLimit
        else { return [] }
        return column.selectedItems.map(\.url)
    }

    /// 폴더 하나만 남아도 다음 컬럼을 열지 않는다. 필터는 마지막 컬럼에만 적용된다.
    var selectionColumnIndex: Int {
        columns.last?.filterBar == nil ? activeIndex : columns.count - 1
    }

    func invertSelection() {
        let index = selectionColumnIndex
        guard columns.indices.contains(index) else { return }
        let column = columns[index]
        var rows = IndexSet(integersIn: column.items.indices)
        rows.subtract(column.tableView.selectedRowIndexes)
        select(in: index, rows: rows, scroll: false)
        focus()
    }

    func clearSelection() {
        guard let column = columns.last else { return }
        column.deselectAll(notify: false)
        refreshFollowers()
        onSelectionChange?()
    }
}
