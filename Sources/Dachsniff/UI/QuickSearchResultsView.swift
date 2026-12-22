import AppKit
import DachsniffCore

/// 퀵서치 결과 표: 아이콘과 이름(맞은 부분 굵게), 위치(가운데 줄임), 크기, 수정일.
/// 끝 가까이 보이면 `onNeedsMore`로 다음 페이지를 부탁한다. 행을 끌어 파일 URL을 내보낸다.
final class QuickSearchResultsView: NSView {
    /// 다음 페이지가 필요할 때(끝에서 `prefetchDistance`행 안쪽이 보일 때).
    var onNeedsMore: (() -> Void)?
    /// 더블클릭.
    var onOpen: (() -> Void)?
    /// 표에 포커스가 있을 때의 키 입력. 처리했으면 true.
    var onKey: ((NSEvent) -> Bool)?
    var onSelectionChange: (() -> Void)?

    let tableView = QuickSearchTableView()
    private(set) var hits: [SearchHit] = []
    private var highlightText = ""
    private let prefetchDistance = 40
    private let formatter = QuickSearchResultFormatter()
    /// 늦게 읽힌 아이콘(외장·네트워크 볼륨 등에서 멈췄던 항목)을 보이는 행에 넣는다.
    private var iconObservation: Observation?

    private enum Column: String, CaseIterable {
        case name, location, size, modified
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
        iconObservation = MetadataLookup.icons.observe { [weak self] keys in self?.refreshIcons(keys) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 아이콘

    /// 결과의 아이콘. 스크롤 중에 행마다 디스크를 읽으면 멈출 수 있어 백그라운드에서 읽고, 늦으면 종류 아이콘을 쓴다.
    private static func icon(for hit: SearchHit) -> NSImage {
        let url = URL(fileURLWithPath: hit.path, isDirectory: hit.isDirectory)
        return MetadataLookup.icons.value(forPath: hit.path, waitForResult: false) {
            BoundedLookup<NSImage>.typeIcon(for: url, isDirectory: hit.isDirectory, isBrowsable: hit.isDirectory && url.pathExtension.isEmpty)
        }
    }

    private func refreshIcons(_ keys: Set<String>) {
        let column = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(Column.name.rawValue))
        guard column >= 0 else { return }
        let visible = tableView.rows(in: tableView.visibleRect)
        for row in visible.lowerBound..<visible.upperBound where hits.indices.contains(row) {
            let hit = hits[row]
            guard keys.contains(ItemListDiff.key(for: URL(fileURLWithPath: hit.path, isDirectory: hit.isDirectory))),
                  let cell = tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? QuickSearchNameCellView else { continue }
            cell.show(name: hit.name, highlighting: highlightText, icon: Self.icon(for: hit))
        }
    }

    // MARK: - 내용

    /// 결과를 바꾼다. `keeping` 경로 중 새 결과에 있는 행을 선택하고 보던 자리를 지킨다. 하나도 없으면 첫 행.
    func show(_ newHits: [SearchHit], highlighting text: String, keeping paths: Set<String> = []) {
        // 색인이 바뀔 때마다 다시 찾지만 대개 결과는 그대로다. 그때는 다시 그리지 않는다.
        if !paths.isEmpty, newHits == hits, text == highlightText { return }
        let origin = hits.isEmpty ? nil : tableView.enclosingScrollView?.contentView.bounds.origin
        hits = newHits
        highlightText = text
        tableView.reloadData()
        guard !hits.isEmpty else {
            tableView.deselectAll(nil)
            return
        }
        let kept = paths.isEmpty ? IndexSet() : IndexSet(hits.indices.filter { paths.contains(hits[$0].path) })
        guard let first = kept.first else {
            select(row: 0)
            return
        }
        tableView.selectRowIndexes(kept, byExtendingSelection: false)
        if let origin { tableView.scroll(origin) } else { tableView.scrollRowToVisible(first) }
    }

    /// 다음 페이지를 붙인다. 이미 있는 경로는 뺀다(페이지 사이에 인덱스가 바뀐 경우).
    func append(_ more: [SearchHit]) {
        let known = Set(hits.map(\.path))
        let fresh = more.filter { !known.contains($0.path) }
        guard !fresh.isEmpty else { return }
        let start = hits.count
        hits.append(contentsOf: fresh)
        tableView.insertRows(at: IndexSet(start..<hits.count), withAnimation: [])
    }

    var selectedHit: SearchHit? {
        let row = tableView.selectedRow
        return hits.indices.contains(row) ? hits[row] : nil
    }

    var selectedHits: [SearchHit] {
        tableView.selectedRowIndexes.compactMap { hits.indices.contains($0) ? hits[$0] : nil }
    }

    /// 선택을 `delta`행 옮긴다(끝에서 멈춘다).
    func moveSelection(by delta: Int) {
        guard !hits.isEmpty else { return }
        let current = tableView.selectedRow
        let target = current < 0 ? (delta > 0 ? 0 : hits.count - 1) : current + delta
        select(row: max(0, min(hits.count - 1, target)))
    }

    /// 한 화면에 보이는 행 수(페이지 이동용).
    var visibleRowCount: Int {
        max(1, Int(tableView.enclosingScrollView?.contentView.bounds.height ?? 0) / Int(tableView.rowHeight + tableView.intercellSpacing.height))
    }

    private func select(row: Int) {
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    // MARK: - 구성

    private func setUp() {
        tableView.style = .inset
        tableView.headerView = FileTableHeaderView()
        tableView.backgroundColor = Theme.content
        tableView.intercellSpacing = NSSize(width: 6, height: tableView.intercellSpacing.height)
        tableView.rowHeight = 22
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked(_:))
        tableView.onKey = { [weak self] event in self?.onKey?(event) ?? false }
        tableView.setDraggingSourceOperationMask(.every, forLocal: false)
        tableView.setDraggingSourceOperationMask(.every, forLocal: true)

        let specs: [(Column, String, CGFloat, CGFloat)] = [
            (.name, "이름", 250, 120), (.location, "위치", 200, 100), (.size, "크기", 80, 50), (.modified, "수정일", 160, 140),
        ]
        for (column, title, width, minWidth) in specs {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            tableColumn.title = title
            tableColumn.width = width
            tableColumn.minWidth = minWidth
            if column == .size { tableColumn.headerCell.alignment = .right }
            tableView.addTableColumn(tableColumn)
        }

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @objc private func doubleClicked(_ sender: Any?) {
        guard tableView.clickedRow >= 0 else { return }
        onOpen?()
    }
}

// MARK: - NSTableViewDataSource

extension QuickSearchResultsView: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        hits.count
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard hits.indices.contains(row) else { return nil }
        return hits[row].url as NSURL
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        NSApp.preventWindowOrdering()
    }
}

// MARK: - NSTableViewDelegate

extension QuickSearchResultsView: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, let column = Column(rawValue: identifier.rawValue),
              hits.indices.contains(row)
        else { return nil }
        if row >= hits.count - prefetchDistance {
            DispatchQueue.main.async { [weak self] in self?.onNeedsMore?() }
        }
        let hit = hits[row]
        if column == .name {
            let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? QuickSearchNameCellView
                ?? QuickSearchNameCellView(identifier: identifier, formatter: formatter)
            cell.show(name: hit.name, highlighting: highlightText, icon: Self.icon(for: hit))
            return cell
        }
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
            ?? FileCellFactory.makeCell(identifier: identifier, hasIcon: false, alignment: column == .size ? .right : .left)
        let label = cell.textField
        label?.textColor = .secondaryLabelColor
        switch column {
        case .name:
            break
        case .location:
            label?.lineBreakMode = .byTruncatingMiddle
            label?.stringValue = formatter.location(of: hit)
            label?.toolTip = hit.path
        case .size:
            label?.stringValue = formatter.size(of: hit)
        case .modified:
            label?.stringValue = formatter.modified(hit)
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        QuickSearchRowView(table: tableView)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        onSelectionChange?()
    }
}

// MARK: - 표 뷰

/// 키 입력을 밖으로 넘기는 표.
final class QuickSearchTableView: NSTableView {
    var onKey: ((NSEvent) -> Bool)?

    override func drawBackground(inClipRect clipRect: NSRect) {
        Theme.content.setFill()
        clipRect.fill()
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}

/// 포커스가 검색 필드에 있어도 선택 행을 강조색으로 그린다(입력하면서 고르는 창이므로).
private final class QuickSearchRowView: ThemedTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}
