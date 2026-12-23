import AppKit
import DachsniffCore

/// 용량 변화 창의 표: 폴더, 위치, 변화, 지금 크기. 처음에는 가장 많이 늘어난 것부터이고 머리글을 눌러 바꾼다.
final class FolderSizeChangesTable: NSView {
    typealias Row = FolderSizeChangeReport.Row

    var onSelectionChange: (() -> Void)?
    /// 더블클릭.
    var onOpen: (() -> Void)?
    /// 오른쪽 클릭한 줄의 문맥 메뉴.
    var menuItems: ((Row) -> [NSMenuItem])?

    let tableView = QuickSearchTableView()
    private(set) var rows: [Row] = []
    /// 늦게 읽힌 이름과 아이콘을 보이는 행에 넣는다.
    private var displayObservation: Observation?

    private enum Column: String, CaseIterable {
        case name, location, change, size
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
        displayObservation = FolderDisplayCache.shared.observe { [weak self] path in self?.refresh(path) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 내용

    /// 내용이 그대로면 다시 그리지 않는다. 고른 폴더는 자리가 바뀌어도 계속 고르고, 목록에서 빠졌으면 아무것도 고르지 않는다.
    func show(_ newRows: [Row]) {
        // 지워졌거나 다시 생긴 폴더를 알아본다.
        FolderDisplayCache.shared.refresh(newRows.map(Self.url))
        reload(newRows)
    }

    private func reload(_ newRows: [Row]) {
        let ordered = sorted(newRows)
        guard ordered != rows else { return }
        let selected = selectedRow?.path
        rows = ordered
        tableView.reloadData()
        let index = rows.firstIndex { $0.path == selected }
        tableView.selectRowIndexes(index.map { IndexSet(integer: $0) } ?? [], byExtendingSelection: false)
        onSelectionChange?()
    }

    private func refresh(_ path: String) {
        guard let row = rows.firstIndex(where: { FolderDisplayCache.matches(path, Self.url($0)) }) else { return }
        tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(Column.allCases.indices))
        if row == tableView.selectedRow { onSelectionChange?() }
    }

    var selectedRow: Row? {
        rows.indices.contains(tableView.selectedRow) ? rows[tableView.selectedRow] : nil
    }

    static func url(_ row: Row) -> URL {
        URL(fileURLWithPath: row.path, isDirectory: true)
    }

    /// 아직 확인하지 못했으면 있다고 본다.
    static func exists(_ row: Row) -> Bool {
        FolderDisplayCache.shared.info(for: url(row))?.exists != false
    }

    // MARK: - 글자

    static func name(_ row: Row) -> String {
        FolderDisplayCache.shared.name(for: url(row)) + (row.separateFolders.isEmpty ? "" : " (나머지)")
    }

    private static func location(_ row: Row) -> String {
        ((row.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
    }

    private static func size(_ row: Row) -> String {
        if let size = row.currentSize { return BrowserStatusText.bytes(size) }
        return exists(row) ? BrowserStatusText.bytes(FolderSizeSample.minimumSize) + " 미만" : "삭제됨"
    }

    private static func toolTip(_ row: Row) -> String {
        guard !row.separateFolders.isEmpty else { return row.path }
        let folders = row.separateFolders.prefix(10).map { ($0 as NSString).abbreviatingWithTildeInPath }
        return (["\(row.path)\n따로 표시한 하위 폴더를 뺀 변화와 크기입니다."] + folders).joined(separator: "\n")
    }

    // MARK: - 정렬

    private func sorted(_ rows: [Row]) -> [Row] {
        guard let order = tableView.sortDescriptors.first, let column = order.key.flatMap(Column.init) else { return rows }
        func precedes(_ left: Row, _ right: Row) -> Bool {
            switch column {
            case .name: return Self.name(left).localizedStandardCompare(Self.name(right)) == .orderedAscending
            case .location: return Self.location(left).localizedStandardCompare(Self.location(right)) == .orderedAscending
            case .change: return left.change < right.change
            case .size: return left.currentSize ?? 0 < right.currentSize ?? 0
            }
        }
        return rows.sorted { order.ascending ? precedes($0, $1) : precedes($1, $0) }
    }

    // MARK: - 구성

    private func setUp() {
        tableView.style = .inset
        tableView.headerView = FileTableHeaderView()
        tableView.backgroundColor = Theme.content
        tableView.intercellSpacing = NSSize(width: 6, height: tableView.intercellSpacing.height)
        tableView.rowHeight = 24
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked(_:))
        tableView.setAccessibilityLabel("변한 폴더 목록")
        let menu = NSMenu()
        menu.delegate = self
        tableView.menu = menu

        let specs: [(Column, String, CGFloat, CGFloat)] = [
            (.name, "폴더", 230, 120), (.location, "위치", 250, 100), (.change, "변화", 90, 80), (.size, "지금 크기", 90, 80),
        ]
        for (column, title, width, minWidth) in specs {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = title
            tableColumn.width = width
            tableColumn.minWidth = minWidth
            let isNumber = column == .change || column == .size
            if isNumber { tableColumn.headerCell.alignment = .right }
            tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: !isNumber)
            tableView.addTableColumn(tableColumn)
        }
        tableView.sortDescriptors = [NSSortDescriptor(key: Column.change.rawValue, ascending: false)]

        let scrollView = NSScrollView(frame: bounds)
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.autoresizingMask = [.width, .height]
        addSubview(scrollView)
    }

    @objc private func doubleClicked(_ sender: Any?) {
        if tableView.clickedRow >= 0 { onOpen?() }
    }
}

// MARK: - NSTableViewDataSource, NSTableViewDelegate

extension FolderSizeChangesTable: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        reload(rows)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, let column = Column(rawValue: identifier.rawValue),
              rows.indices.contains(index) else { return nil }
        let row = rows[index]
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
            ?? FileCellFactory.makeCell(
                identifier: identifier, hasIcon: column == .name, alignment: column == .change || column == .size ? .right : .left)
        let label = cell.textField
        switch column {
        case .name:
            cell.imageView?.image = FolderDisplayCache.shared.icon(for: Self.url(row))
            label?.stringValue = Self.name(row)
            label?.toolTip = Self.toolTip(row)
        case .location:
            label?.stringValue = Self.location(row)
            label?.textColor = .secondaryLabelColor
        case .change:
            label?.stringValue = FolderSizeHistoryText.change(row.change)
            label?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        case .size:
            label?.stringValue = Self.size(row)
            label?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            label?.textColor = .secondaryLabelColor
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ThemedTableRowView(table: tableView)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        onSelectionChange?()
    }
}

// MARK: - 문맥 메뉴

extension FolderSizeChangesTable: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard rows.indices.contains(tableView.clickedRow) else { return }
        menuItems?(rows[tableView.clickedRow]).forEach(menu.addItem)
    }
}
