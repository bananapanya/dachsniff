import AppKit
import DachsniffCore

/// 비교 결과 표: 상대 경로, 왼쪽의 크기·수정일, 무엇이 다른지, 오른쪽의 크기·수정일.
final class FolderCompareResultsView: NSView {
    private typealias Column = FolderCompareSort.Key

    var onSelectionChange: (() -> Void)?
    /// 고른 줄이 모두 목록에서 사라졌을 때(복사했거나, 내용이 같았다). `onSelectionChange`보다 먼저 불린다.
    var onSelectionVanish: (() -> Void)?
    var onSort: ((FolderCompareSort) -> Void)?
    /// 더블클릭한 줄. 오른쪽 크기·수정일 칸을 눌렀으면 `.right`, 왼쪽이면 `.left`, 그 밖에는 nil.
    var onOpen: ((FolderCompareRow, FolderCompareSide?) -> Void)?
    /// 표에 포커스가 있을 때의 키 입력. 처리했으면 true.
    var onKey: ((NSEvent) -> Bool)? {
        get { tableView.onKey }
        set { tableView.onKey = newValue }
    }
    /// 문맥 메뉴를 채운다. 고르지 않은 줄을 눌렀으면 그 줄만 넘긴다.
    var menuItems: (([FolderCompareRow]) -> [NSMenuItem])?

    let tableView = QuickSearchTableView()
    private(set) var rows: [FolderCompareRow] = []
    private var comparison: FolderComparison?
    /// 복사하고 있는 줄과 놓을 쪽.
    private var copying: [Int: FolderCompareSide] = [:]
    private var isReloading = false
    private var didFitColumns = false
    private let formatter = FileItemFormatter()
    private var iconObservation: Observation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
        iconObservation = MetadataLookup.icons.observe { [weak self] keys in self?.refreshIcons(keys) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    // MARK: - 내용

    var selectedRows: [FolderCompareRow] {
        tableView.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0] : nil }
    }

    /// 줄을 바꾼다. 남아 있는 줄의 선택과 보던 자리를 지킨다.
    func show(_ newRows: [FolderCompareRow], of comparison: FolderComparison?, copying: [Int: FolderCompareSide]) {
        let selected = Set(selectedRows.map(\.id))
        let anchor = visibleAnchor()
        rows = newRows
        self.comparison = comparison
        self.copying = copying
        isReloading = true
        tableView.reloadData()
        let kept = selected.isEmpty ? IndexSet() : IndexSet(rows.indices.filter { selected.contains(rows[$0].id) })
        tableView.selectRowIndexes(kept, byExtendingSelection: false)
        restore(anchor)
        isReloading = false
        if !selected.isEmpty, kept.isEmpty { onSelectionVanish?() }
        onSelectionChange?()
    }

    func scrollToTop() {
        if !rows.isEmpty { tableView.scrollRowToVisible(0) }
    }

    /// 지금 보이는 줄들과, 맨 위 줄이 화면에서 놓인 자리.
    private func visibleAnchor() -> (ids: [Int], offset: CGFloat)? {
        let visible = tableView.rows(in: tableView.visibleRect)
        guard visible.length > 0, visible.location > 0, rows.indices.contains(visible.location) else { return nil }
        let last = min(visible.upperBound, rows.count)
        return (rows[visible.location..<last].map(\.id), tableView.rect(ofRow: visible.location).minY - tableView.visibleRect.minY)
    }

    /// 위쪽 줄이 사라져도(내용을 확인하는 동안 계속 준다) 보던 줄이 제자리에 있게 한다.
    private func restore(_ anchor: (ids: [Int], offset: CGFloat)?) {
        guard let anchor, let clip = tableView.enclosingScrollView?.contentView else { return }
        let places = Dictionary(rows.enumerated().lazy.map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        guard let row = anchor.ids.lazy.compactMap({ places[$0] }).first else { return }
        let y = tableView.rect(ofRow: row).minY - anchor.offset
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: clip.bounds.minX, y: y), size: clip.bounds.size)).origin)
        tableView.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    /// 처음 자리를 잡을 때 이름 칸이 남는 너비를 채운다. 그 뒤로는 창 크기를 따라간다.
    override func layout() {
        super.layout()
        guard !didFitColumns, bounds.width > 0 else { return }
        didFitColumns = true
        tableView.sizeToFit()
    }

    // MARK: - 아이콘

    /// 항목이 있는 쪽의 아이콘. 스크롤 중에 디스크를 기다리지 않게 백그라운드에서 읽고, 늦으면 종류 아이콘을 쓴다.
    private func icon(for row: FolderCompareRow) -> NSImage {
        guard let url = url(for: row) else { return FolderDisplayCache.placeholderIcon }
        let isFolder = url.hasDirectoryPath
        return MetadataLookup.icons.value(forPath: url.path, waitForResult: false) {
            BoundedLookup<NSImage>.typeIcon(for: url, isDirectory: isFolder, isBrowsable: isFolder && url.pathExtension.isEmpty)
        }
    }

    private func url(for row: FolderCompareRow) -> URL? {
        comparison?.url(of: row, on: row.items.left == nil ? .right : .left)
    }

    private func refreshIcons(_ keys: Set<String>) {
        let visible = tableView.rows(in: tableView.visibleRect)
        for index in visible.lowerBound..<visible.upperBound where rows.indices.contains(index) {
            guard let url = url(for: rows[index]), keys.contains(ItemListDiff.key(for: url)),
                  let cell = tableView.view(atColumn: 0, row: index, makeIfNecessary: false) as? FolderCompareNameCellView else { continue }
            cell.show(path: rows[index].path, icon: icon(for: rows[index]))
        }
    }

    // MARK: - 구성

    private func setUp() {
        tableView.style = .inset
        tableView.headerView = FileTableHeaderView()
        tableView.backgroundColor = Theme.content
        tableView.intercellSpacing = NSSize(width: 10, height: tableView.intercellSpacing.height)
        tableView.rowHeight = 22
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = false
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked(_:))
        let menu = NSMenu()
        menu.delegate = self
        tableView.menu = menu

        let specs: [(Column, String, CGFloat, CGFloat)] = [
            (.path, "이름", 280, 160), (.leftSize, "왼쪽 크기", 78, 60), (.leftDate, "왼쪽 수정일", 152, 70),
            (.status, "차이", 160, 110), (.rightSize, "오른쪽 크기", 82, 60), (.rightDate, "오른쪽 수정일", 152, 70),
        ]
        for (key, title, width, minWidth) in specs {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
            column.title = title
            column.minWidth = minWidth
            column.width = width
            // 크기와 날짜는 큰 것(최신)부터.
            column.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: key == .path || key == .status)
            if Self.isSize(key) { column.headerCell.alignment = .right }
            tableView.addTableColumn(column)
        }
        tableView.sortDescriptors = [NSSortDescriptor(key: Column.path.rawValue, ascending: true)]

        let scrollView = FileTableScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.backgroundColor = Theme.content
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private static func isSize(_ column: Column) -> Bool { column == .leftSize || column == .rightSize }

    private static func side(of column: Column) -> FolderCompareSide? {
        switch column {
        case .leftSize, .leftDate: return .left
        case .rightSize, .rightDate: return .right
        case .path, .status: return nil
        }
    }

    private func column(at index: Int) -> Column? {
        guard tableView.tableColumns.indices.contains(index) else { return nil }
        return Column(rawValue: tableView.tableColumns[index].identifier.rawValue)
    }

    @objc private func doubleClicked(_ sender: Any?) {
        guard rows.indices.contains(tableView.clickedRow) else { return }
        onOpen?(rows[tableView.clickedRow], column(at: tableView.clickedColumn).flatMap(Self.side))
    }
}

// MARK: - NSTableViewDataSource, NSTableViewDelegate

extension FolderCompareResultsView: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first, let key = descriptor.key.flatMap(Column.init(rawValue:)) else { return }
        onSort?(FolderCompareSort(key: key, ascending: descriptor.ascending))
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, let column = Column(rawValue: identifier.rawValue),
              rows.indices.contains(index) else { return nil }
        let row = rows[index]
        if column == .path {
            let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? FolderCompareNameCellView
                ?? FolderCompareNameCellView(identifier: identifier)
            cell.show(path: row.path, icon: icon(for: row))
            return cell
        }
        let item = Self.side(of: column).flatMap { row.items[$0] }
        if column == .leftDate || column == .rightDate {
            let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? FileDateCellView
                ?? FileDateCellView(identifier: identifier)
            cell.show(item.map { formatter.dateLabels(for: $0.modificationDate) } ?? [""], font: .systemFont(ofSize: NSFont.systemFontSize))
            // 양쪽에 다 있으면 더 최신인 쪽이 눈에 띄게 한다.
            cell.textField?.textColor = row.newerSide == Self.side(of: column) && row.newerSide != nil ? .labelColor : .secondaryLabelColor
            return cell
        }
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
            ?? FileCellFactory.makeCell(identifier: identifier, hasIcon: false, alignment: Self.isSize(column) ? .right : .left)
        if column == .status {
            cell.textField?.stringValue = copying[row.id].map(FolderCompareText.copying) ?? FolderCompareText.status(of: row)
            cell.textField?.toolTip = FolderCompareText.statusHelp(of: row)
            cell.textField?.lineBreakMode = .byTruncatingTail
        } else {
            cell.textField?.stringValue = item.map { BrowserStatusText.bytes($0.size) } ?? ""
            // 줄여 적으면 같아 보여도 바이트 수는 다를 수 있다.
            cell.textField?.toolTip = item.map { "\(FolderCompareText.count(Int($0.size)))바이트" }
            cell.textField?.textColor = .secondaryLabelColor
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ThemedTableRowView(table: tableView)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !isReloading { onSelectionChange?() }
    }
}

// MARK: - 문맥 메뉴

extension FolderCompareResultsView: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let clicked = tableView.clickedRow
        guard rows.indices.contains(clicked) else { return }
        let targets = tableView.isRowSelected(clicked) ? selectedRows : [rows[clicked]]
        menuItems?(targets).forEach(menu.addItem)
    }
}
