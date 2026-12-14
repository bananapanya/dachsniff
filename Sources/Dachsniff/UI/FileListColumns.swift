import AppKit
import DachsniffCore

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
    private var fittedViewport: CGFloat?
    private var fitScheduled = false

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
        if let clip = tableView.enclosingScrollView?.contentView {
            clip.postsFrameChangedNotifications = true
            center.addObserver(self, selector: #selector(clipDidResize(_:)), name: NSView.frameDidChangeNotification, object: clip)
        }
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
        defer {
            isApplying = false
            fittedViewport = nil
            scheduleFit()
        }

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

    @objc private func clipDidResize(_ notification: Notification) {
        scheduleFit()
    }

    /// 스크롤 막대가 나타나거나 사라지면 한 번에 여러 번 프레임이 바뀌므로 마지막 폭을 사용한다.
    private func scheduleFit() {
        guard !fitScheduled else { return }
        fitScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.fitScheduled = false
            self?.fitColumns()
        }
    }

    /// 스크롤 위치나 행 수가 아니라 실제 표시 폭이 달라졌을 때만 열 자체의 너비를 바꾼다.
    /// 행을 다시 읽거나 헤더를 새로 만들지 않아 선택·이름 편집·스크롤을 유지한다.
    private func fitColumns() {
        guard !isApplying, let scroll = tableView.enclosingScrollView,
              let header = tableView.headerView, header.resizedColumn < 0, header.draggedColumn < 0,
              let first = tableView.tableColumns.first, tableView.numberOfColumns == layout.entries.count else { return }
        // 폴더를 읽기 전에는 세로 막대가 숨어 있다. 목록이 채워질 때 열이 밀리지 않도록 자리를 남긴다.
        let scroller = scroll.verticalScroller.map {
            NSScroller.scrollerWidth(for: $0.controlSize, scrollerStyle: scroll.scrollerStyle)
        } ?? 0
        let viewport = min(scroll.contentView.bounds.width, scroll.bounds.width - scroller)
        guard viewport > 0, fittedViewport != viewport else { return }
        isApplying = true
        defer { isApplying = false }
        fittedViewport = viewport
        // .inset 표의 양 끝에는 열 간격 이외에 AppKit이 더하는 여백이 있다.
        let spacing = tableView.intercellSpacing.width
        let firstRect = tableView.rect(ofColumn: 0)
        let inset = firstRect.minX + max(0, firstRect.width - first.width - spacing)
        let widths = layout.fittedWidths(viewport: viewport, inset: inset, spacing: spacing)
        for (column, width) in zip(tableView.tableColumns, widths) where column.width != width {
            column.width = width
        }
    }

    @objc private func columnDidMove(_ notification: Notification) {
        guard !isApplying else { return }
        let order = tableView.tableColumns.compactMap { listColumn(for: $0) }
        guard order != layout.columns else { return }

        // 바뀐 위치를 하나씩 `move`로 옮겨 구성의 불변식을 그대로 지킨다.
        for (index, column) in order.enumerated() {
            layout.move(column, to: index)
        }
        fittedViewport = nil
        scheduleFit()
        onUserChange?(layout)
    }

    @objc private func columnDidResize(_ notification: Notification) {
        // 창 크기 변화에 따른 자동 조정은 저장하지 않고, 헤더에서 직접 끈 경우만 반영한다.
        guard !isApplying,
              let header = tableView.headerView, header.resizedColumn >= 0,
              let tableColumn = notification.userInfo?["NSTableColumn"] as? NSTableColumn,
              tableView.column(withIdentifier: tableColumn.identifier) == header.resizedColumn,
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
