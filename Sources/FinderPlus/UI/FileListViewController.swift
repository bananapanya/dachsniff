import AppKit
import Quartz
import FinderPlusCore

/// 파일 목록 표시, 정렬, 선택.
final class FileListViewController: NSViewController {
    var onOpen: (([FileItem]) -> Void)?
    /// ⌘-더블클릭. 없으면 `onOpen`으로 연다.
    var onOpenInNewTab: (([FileItem]) -> Void)?
    var onBack: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var contextMenu: NSMenu? {
        didSet { tableView.menu = contextMenu }
    }

    private let tableView = FileTableView()
    private let formatter = FileItemFormatter()
    private let previewService = PreviewService()
    private var items: [FileItem] = []
    private let layoutStore: ColumnLayoutStore?
    private let initialLayout: ColumnLayout
    private lazy var columns = FileListColumns(tableView: tableView, layout: initialLayout)
    /// `items`가 지금 어떤 정렬로 놓여 있는지. 구성이 바뀔 때 다시 정렬할지 판단한다.
    private var appliedSort: (key: SortKey, ascending: Bool)

    /// - Parameter layoutStore: 컬럼 구성을 읽고 쓰는 저장소. 시작 구성은 여기서 읽는다.
    ///   nil이면 기본 구성으로 시작하고 저장하지 않는다(구성 관리를 호출자가 맡는 경우).
    init(layoutStore: ColumnLayoutStore? = ColumnLayoutStore(defaults: AppStorage.defaults)) {
        self.layoutStore = layoutStore
        initialLayout = layoutStore?.load() ?? .standard
        appliedSort = (initialLayout.sortKey, initialLayout.sortAscending)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 외부 인터페이스

    /// 사용자가 컬럼 표시·순서·너비·정렬을 바꿨을 때 호출된다. 저장소가 있으면 이미 저장된 뒤다.
    var onLayoutChange: ((ColumnLayout) -> Void)?

    /// 현재 컬럼 구성. 대입하면 테이블에 반영하고 목록을 다시 정렬한다(저장하지 않고 `onLayoutChange`도 부르지 않는다).
    var layout: ColumnLayout {
        get { columns.layout }
        set {
            columns.apply(newValue)
            resort()
        }
    }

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
        items = FileItemSorter.sorted(newItems, by: columns.layout.sortKey, ascending: columns.layout.sortAscending)
        appliedSort = (columns.layout.sortKey, columns.layout.sortAscending)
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
        tableView.dataSource = self
        tableView.delegate = self
        columns.apply(columns.layout)
        columns.onUserChange = { [weak self] layout in
            self?.userChangedLayout(layout)
        }
        tableView.style = .fullWidth
        tableView.rowHeight = 22
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.target = self
        tableView.doubleAction = #selector(openClickedRow)
        tableView.onKeyCommand = { [weak self] command in
            self?.handle(command) ?? false
        }
    }

    private func userChangedLayout(_ layout: ColumnLayout) {
        if appliedSort != (layout.sortKey, layout.sortAscending) {
            resort()
        }
        layoutStore?.save(layout)
        onLayoutChange?(layout)
    }

    private func resort() {
        let layout = columns.layout
        items = FileItemSorter.sorted(items, by: layout.sortKey, ascending: layout.sortAscending)
        appliedSort = (layout.sortKey, layout.sortAscending)
        tableView.reloadData()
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
        let commandHeld = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        if commandHeld, let onOpenInNewTab {
            onOpenInNewTab([item])
        } else {
            onOpen?([item])
        }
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
        guard let descriptor = tableView.sortDescriptors.first else { return }
        columns.userChangedSort(descriptor)
    }
}

// MARK: - NSTableViewDelegate

extension FileListViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let item = item(at: row),
              let column = columns.listColumn(for: tableColumn) else { return nil }

        let cell = dequeueCell(for: column)
        configure(cell, column: column, item: item)
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
        columns.allowsReorder(from: columnIndex, to: newColumnIndex)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        previewService.refresh()
        onSelectionChange?()
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        item(at: row)?.name
    }

    private func dequeueCell(for column: ListColumn) -> NSTableCellView {
        let identifier = NSUserInterfaceItemIdentifier(column.rawValue)
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            return reused
        }
        return FileCellFactory.makeCell(
            identifier: identifier,
            hasIcon: column == .name,
            alignment: column == .size ? .right : .left
        )
    }

    private func configure(_ cell: NSTableCellView, column: ListColumn, item: FileItem) {
        cell.textField?.stringValue = formatter.text(for: column, item)
        if column == .name {
            cell.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
        }
        cell.textField?.textColor = column == .name ? .labelColor : .secondaryLabelColor
        cell.alphaValue = item.isHidden ? 0.5 : 1
    }
}
