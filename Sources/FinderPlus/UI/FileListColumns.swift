import AppKit
import FinderPlusCore

/// 목록 테이블의 컬럼 구성. `ColumnLayout`을 테이블 컬럼으로 옮기고,
/// 사용자가 바꾼 표시·순서·너비·정렬을 다시 `ColumnLayout`에 반영한다.
@MainActor
final class FileListColumns: NSObject, NSMenuDelegate {
    /// 사용자가 구성을 바꿨을 때(프로그램이 `apply`한 경우는 제외) 호출된다.
    var onUserChange: ((ColumnLayout) -> Void)?

    private(set) var layout: ColumnLayout
    /// 헤더에 표시할 정렬. 보기 설정의 정렬은 보이지 않는 컬럼의 키일 수도 있어 구성의 정렬과 따로 둔다.
    private var displayedSort: (key: SortKey, ascending: Bool)
    private let tableView: NSTableView
    /// 구성을 테이블에 반영하는 중에는 테이블이 보내는 알림을 무시한다.
    private var isApplying = false

    init(tableView: NSTableView, layout: ColumnLayout) {
        self.tableView = tableView
        self.layout = layout
        displayedSort = (layout.sortKey, layout.sortAscending)
        super.init()

        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.headerView?.menu = makeHeaderMenu()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(columnDidMove), name: NSTableView.columnDidMoveNotification, object: tableView)
        center.addObserver(self, selector: #selector(columnDidResize), name: NSTableView.columnDidResizeNotification, object: tableView)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - 구성 반영

    /// 구성을 테이블에 반영한다. 사용자 변경으로 취급하지 않는다. `sort`가 있으면 헤더에 그 정렬을 표시한다.
    func apply(_ newLayout: ColumnLayout, sort: (key: SortKey, ascending: Bool)? = nil) {
        layout = newLayout
        displayedSort = sort ?? (newLayout.sortKey, newLayout.sortAscending)
        rebuild()
    }

    func listColumn(for tableColumn: NSTableColumn?) -> ListColumn? {
        tableColumn.flatMap { ListColumn(rawValue: $0.identifier.rawValue) }
    }

    /// 이름 컬럼은 맨 앞에 고정이라 앞으로도 뒤로도 넘나들 수 없다.
    func allowsReorder(from: Int, to: Int) -> Bool {
        from > 0 && to > 0
    }

    /// 헤더 클릭으로 정렬이 바뀌었을 때.
    func userChangedSort(_ descriptor: NSSortDescriptor) {
        guard !isApplying, let key = descriptor.key.flatMap(SortKey.init(rawValue:)) else { return }
        layout.setSort(key, ascending: descriptor.ascending)
        displayedSort = (key, descriptor.ascending)
        onUserChange?(layout)
    }

    private func rebuild() {
        isApplying = true
        defer { isApplying = false }

        let selection = tableView.selectedRowIndexes
        for column in tableView.tableColumns {
            tableView.removeTableColumn(column)
        }
        for entry in layout.entries {
            tableView.addTableColumn(makeTableColumn(entry))
        }
        tableView.sortDescriptors = [NSSortDescriptor(key: displayedSort.key.rawValue, ascending: displayedSort.ascending)]
        tableView.selectRowIndexes(selection, byExtendingSelection: false)
    }

    private func makeTableColumn(_ entry: ColumnLayout.Entry) -> NSTableColumn {
        let column = entry.column
        let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
        tableColumn.title = column.title
        tableColumn.minWidth = column.minWidth
        tableColumn.width = entry.width
        tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.sortKey.rawValue, ascending: true)
        return tableColumn
    }

    // MARK: - 순서와 너비

    @objc private func columnDidMove(_ notification: Notification) {
        guard !isApplying else { return }
        let order = tableView.tableColumns.compactMap { listColumn(for: $0) }
        guard order != layout.columns else { return }

        // 바뀐 위치를 하나씩 `move`로 옮겨 구성의 불변식을 그대로 지킨다.
        for (index, column) in order.enumerated() {
            layout.move(column, to: index)
        }
        onUserChange?(layout)
    }

    @objc private func columnDidResize(_ notification: Notification) {
        // 창 크기 변화에 따른 자동 조정은 저장하지 않고, 헤더에서 직접 끈 경우만 반영한다.
        guard !isApplying,
              let header = tableView.headerView, header.resizedColumn >= 0,
              let tableColumn = notification.userInfo?["NSTableColumn"] as? NSTableColumn,
              let column = listColumn(for: tableColumn) else { return }

        let before = layout
        layout.setWidth(Double(tableColumn.width), for: column)
        if layout != before {
            onUserChange?(layout)
        }
    }

    // MARK: - 헤더 메뉴

    private func makeHeaderMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for column in ListColumn.allCases {
            let item = NSMenuItem(title: column.title, action: #selector(toggleColumn(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = column.rawValue
            item.state = layout.isVisible(column) ? .on : .off
            item.isEnabled = !column.isRequired
            menu.addItem(item)
        }
    }

    @objc private func toggleColumn(_ sender: NSMenuItem) {
        guard let column = (sender.representedObject as? String).flatMap(ListColumn.init(rawValue:)) else { return }
        layout.toggle(column)
        if column.sortKey == displayedSort.key, !layout.isVisible(column) {
            displayedSort = (layout.sortKey, layout.sortAscending)
        }
        rebuild()
        onUserChange?(layout)
    }
}
