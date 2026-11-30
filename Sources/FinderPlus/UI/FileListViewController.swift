import AppKit
import Quartz
import FinderPlusCore

/// 파일 목록 표시, 정렬, 선택.
final class FileListViewController: NSViewController {
    var onOpen: (([FileItem]) -> Void)?
    var onBack: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var contextMenu: NSMenu? {
        didSet { tableView.menu = contextMenu }
    }

    private enum Column: String, CaseIterable {
        case name, modified, size, kind

        var identifier: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier(rawValue) }

        var title: String {
            switch self {
            case .name: return "이름"
            case .modified: return "수정일"
            case .size: return "크기"
            case .kind: return "종류"
            }
        }

        var width: CGFloat {
            switch self {
            case .name: return 420
            case .modified: return 170
            case .size: return 90
            case .kind: return 160
            }
        }
    }

    private let tableView = FileTableView()
    private let formatter = FileItemFormatter()
    private let previewService = PreviewService()
    private var items: [FileItem] = []
    private var sortKey: SortKey = .name
    private var ascending = true

    // MARK: - 외부 인터페이스

    var itemCount: Int { items.count }

    var selectedItems: [FileItem] {
        tableView.selectedRowIndexes.compactMap { item(at: $0) }
    }

    /// 액션 대상. 선택되지 않은 행을 우클릭했으면 그 행, 아니면 선택 항목.
    var actionItems: [FileItem] {
        let clickedRow = tableView.clickedRow
        guard let clicked = item(at: clickedRow), !tableView.selectedRowIndexes.contains(clickedRow) else {
            return selectedItems
        }
        return [clicked]
    }

    func show(_ newItems: [FileItem]) {
        items = FileItemSorter.sorted(newItems, by: sortKey, ascending: ascending)
        tableView.reloadData()
        tableView.deselectAll(nil)
        if !items.isEmpty {
            tableView.scrollRowToVisible(0)
        }
        previewService.refresh()
    }

    func select(_ url: URL) {
        guard let row = items.firstIndex(where: { $0.url.path == url.path }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    func focus() {
        view.window?.makeFirstResponder(tableView)
    }

    func togglePreview() {
        previewService.toggle()
    }

    // MARK: - 뷰 구성

    override func loadView() {
        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        view = scrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureTable()
        configurePreview()
    }

    private func configureTable() {
        for column in Column.allCases {
            tableView.addTableColumn(makeTableColumn(column))
        }
        tableView.dataSource = self
        tableView.delegate = self
        tableView.style = .fullWidth
        tableView.rowHeight = 22
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.target = self
        tableView.doubleAction = #selector(openClickedRow)
        tableView.sortDescriptors = [NSSortDescriptor(key: sortKey.rawValue, ascending: ascending)]
        tableView.onKeyCommand = { [weak self] command in
            self?.handle(command) ?? false
        }
    }

    private func makeTableColumn(_ column: Column) -> NSTableColumn {
        let tableColumn = NSTableColumn(identifier: column.identifier)
        tableColumn.title = column.title
        tableColumn.width = column.width
        tableColumn.minWidth = 60
        tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: true)
        return tableColumn
    }

    private func configurePreview() {
        previewService.urlsProvider = { [weak self] in
            self?.selectedItems.map(\.url) ?? []
        }
        previewService.keyHandler = { [weak self] event in
            self?.forwardPreviewKey(event) ?? false
        }
    }

    // MARK: - 입력 처리

    @objc private func openClickedRow() {
        guard let item = item(at: tableView.clickedRow) else { return }
        onOpen?([item])
    }

    private func handle(_ command: FileListKeyCommand) -> Bool {
        switch command {
        case .open: onOpen?(selectedItems)
        case .preview: previewService.toggle()
        case .back: onBack?()
        }
        return true
    }

    /// Quick Look이 떠 있을 때 위/아래 화살표로 선택을 옮긴다.
    private func forwardPreviewKey(_ event: NSEvent) -> Bool {
        let upDownKeyCodes: Set<UInt16> = [125, 126]
        guard upDownKeyCodes.contains(event.keyCode) else { return false }
        tableView.keyDown(with: event)
        return true
    }

    private func item(at row: Int) -> FileItem? {
        items.indices.contains(row) ? items[row] : nil
    }

    // MARK: - Quick Look 응답자 체인

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        previewService.attach(to: panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        previewService.detach(from: panel)
    }
}

// MARK: - NSTableViewDataSource

extension FileListViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key.flatMap({ SortKey(rawValue: $0) }) else { return }

        sortKey = key
        ascending = descriptor.ascending
        items = FileItemSorter.sorted(items, by: sortKey, ascending: ascending)
        tableView.reloadData()
    }
}

// MARK: - NSTableViewDelegate

extension FileListViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let item = item(at: row),
              let column = tableColumn.flatMap({ Column(rawValue: $0.identifier.rawValue) }) else { return nil }

        let cell = dequeueCell(for: column)
        configure(cell, column: column, item: item)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        previewService.refresh()
        onSelectionChange?()
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        item(at: row)?.name
    }

    private func dequeueCell(for column: Column) -> NSTableCellView {
        if let reused = tableView.makeView(withIdentifier: column.identifier, owner: self) as? NSTableCellView {
            return reused
        }
        return FileCellFactory.makeCell(
            identifier: column.identifier,
            hasIcon: column == .name,
            alignment: column == .size ? .right : .left
        )
    }

    private func configure(_ cell: NSTableCellView, column: Column, item: FileItem) {
        switch column {
        case .name:
            cell.textField?.stringValue = item.name
            cell.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
        case .modified:
            cell.textField?.stringValue = formatter.modified(item)
        case .size:
            cell.textField?.stringValue = formatter.size(item)
        case .kind:
            cell.textField?.stringValue = formatter.kind(item)
        }
        cell.textField?.textColor = column == .name ? .labelColor : .secondaryLabelColor
        cell.alphaValue = item.isHidden ? 0.5 : 1
    }
}
