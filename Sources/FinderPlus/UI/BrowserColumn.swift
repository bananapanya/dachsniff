import AppKit
import FinderPlusCore

/// 컬럼 보기의 폴더 컬럼 하나: 폴더 내용을 읽어 정렬해 보여 주고, 선택을 컬럼 보기에 알린다.
///
/// 선택을 코드로 바꿀 때(`select(_:notify:)`의 `notify: false`, 다시 읽은 뒤 선택 복원)는
/// `onSelectionChange`를 부르지 않는다. 사용자가 바꾼 선택만 알린다.
final class BrowserColumn: NSObject {
    /// 폴더를 읽는 함수(폴더, 숨김 파일 포함 여부). 백그라운드 스레드에서 불린다.
    typealias Loader = (URL, Bool) throws -> [FileItem]

    let directory: URL
    let tableView = ColumnTableView()
    let view = NSView()
    let handle = ColumnResizeHandle()
    var width: CGFloat

    private(set) var items: [FileItem] = []
    private(set) var isLoaded = false
    private(set) var loadError: Error?

    var onSelectionChange: ((BrowserColumn) -> Void)?
    var onDoubleClick: ((BrowserColumn, FileItem) -> Void)?
    var onKeyCommand: ((BrowserColumn, ColumnKeyCommand) -> Bool)?
    var onFocus: ((BrowserColumn) -> Void)?
    /// 읽기가 끝났을 때(실패 포함). 선택 복원으로 선택이 달라졌으면 `selectionChanged`가 true.
    var onLoad: ((BrowserColumn, _ selectionChanged: Bool) -> Void)?
    weak var dragDropDelegate: ColumnDragDropDelegate? {
        didSet { registerDragTypes() }
    }

    var sort: (key: SortKey, ascending: Bool) {
        didSet { resort() }
    }
    var cutKeys: Set<String> = [] {
        didSet { if cutKeys != oldValue { reloadKeepingSelection() } }
    }
    var font: NSFont = .systemFont(ofSize: NSFont.systemFontSize) {
        didSet {
            tableView.rowHeight = Self.rowHeight(for: font)
            reloadKeepingSelection()
        }
    }

    private let scrollView = NSScrollView()
    private var loadGeneration = 0
    /// 읽기 전에 요청받은 선택. 읽은 뒤 적용한다.
    private var pendingSelection: [URL] = []
    private var pendingSelectFirst = false
    private var isApplyingSelection = false

    init(directory: URL, width: CGFloat, sort: (key: SortKey, ascending: Bool)) {
        self.directory = directory
        self.width = width
        self.sort = sort
        super.init()
        configureViews()
    }

    // MARK: - 조회

    var selectedItems: [FileItem] {
        tableView.selectedRowIndexes.compactMap(item(at:))
    }

    /// 선택한 항목. 아직 읽지 않았으면 읽은 뒤 선택할 항목.
    var selectedOrPendingURLs: [URL] {
        isLoaded ? selectedItems.map(\.url) : pendingSelection
    }

    func item(at row: Int) -> FileItem? {
        items.indices.contains(row) ? items[row] : nil
    }

    func row(for url: URL) -> Int? {
        let key = Self.key(url)
        return items.firstIndex { Self.key($0.url) == key }
    }

    /// 경로 비교용 키(표준화, NFC).
    static func key(_ url: URL) -> String {
        url.standardizedFileURL.path.precomposedStringWithCanonicalMapping
    }

    // MARK: - 읽기

    func load(using loader: @escaping Loader, includeHidden: Bool) {
        if isLoaded {
            pendingSelection = selectedItems.map(\.url)
        }
        loadGeneration += 1
        let generation = loadGeneration
        let directory = self.directory
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try loader(directory, includeHidden) }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation else { return }
                self.apply(result)
            }
        }
    }

    /// 이미 읽은 항목을 넣는다(정렬은 여기서 한다). 선택은 URL로 복원한다.
    func setItems(_ newItems: [FileItem]) {
        if isLoaded {
            pendingSelection = selectedItems.map(\.url)
        }
        loadGeneration += 1
        apply(.success(newItems))
    }

    private func apply(_ result: Result<[FileItem], Error>) {
        let before = isLoaded ? selectedItems.map { Self.key($0.url) } : pendingSelection.map(Self.key)
        switch result {
        case .success(let loaded):
            items = FileItemSorter.sorted(loaded, by: sort.key, ascending: sort.ascending)
            loadError = nil
        case .failure(let error):
            items = []
            loadError = error
        }
        isLoaded = true
        tableView.reloadData()

        let wanted = pendingSelection
        pendingSelection = []
        setSelection(rows: IndexSet(wanted.compactMap(row(for:))))
        if pendingSelectFirst, tableView.selectedRowIndexes.isEmpty, !items.isEmpty {
            setSelection(rows: IndexSet(integer: 0))
        }
        let changed = pendingSelectFirst || before != selectedItems.map { Self.key($0.url) }
        pendingSelectFirst = false
        if let first = tableView.selectedRowIndexes.first {
            tableView.scrollRowToVisible(first)
        }
        onLoad?(self, changed)
    }

    // MARK: - 선택

    /// `notify`가 false면 선택 변경을 알리지 않는다. 읽기 전이면 읽은 뒤 적용한다(이때는 알리지 않는다).
    func select(_ urls: [URL], notify: Bool) {
        guard isLoaded else {
            pendingSelection = urls
            return
        }
        let rows = IndexSet(urls.compactMap(row(for:)))
        if notify {
            tableView.selectRowIndexes(rows, byExtendingSelection: false)
        } else {
            setSelection(rows: rows)
        }
        if let first = rows.first {
            tableView.scrollRowToVisible(first)
        }
    }

    /// 첫 항목을 선택하고 알린다(→로 폴더에 들어갈 때). 읽기 전이면 읽은 뒤 한다.
    func selectFirstIfEmpty() {
        guard isLoaded else {
            pendingSelectFirst = pendingSelection.isEmpty
            return
        }
        guard tableView.selectedRowIndexes.isEmpty, !items.isEmpty else { return }
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tableView.scrollRowToVisible(0)
    }

    func deselectAll(notify: Bool) {
        pendingSelection = []
        pendingSelectFirst = false
        if notify {
            tableView.deselectAll(nil)
        } else {
            setSelection(rows: [])
        }
    }

    private func setSelection(rows: IndexSet) {
        isApplyingSelection = true
        tableView.selectRowIndexes(rows, byExtendingSelection: false)
        isApplyingSelection = false
    }

    private func resort() {
        guard isLoaded else { return }
        let selected = selectedItems.map(\.url)
        items = FileItemSorter.sorted(items, by: sort.key, ascending: sort.ascending)
        tableView.reloadData()
        setSelection(rows: IndexSet(selected.compactMap(row(for:))))
    }

    private func reloadKeepingSelection() {
        let selection = tableView.selectedRowIndexes
        tableView.reloadData()
        setSelection(rows: selection)
    }

    // MARK: - 뷰 구성

    static func rowHeight(for font: NSFont) -> CGFloat {
        max(20, ceil(font.pointSize) + 8)
    }

    private func configureViews() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .inset
        tableView.rowHeight = Self.rowHeight(for: font)
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked)
        tableView.onKeyCommand = { [weak self] command in
            guard let self else { return false }
            return self.onKeyCommand?(self, command) ?? false
        }
        tableView.onFocus = { [weak self] in
            guard let self else { return }
            self.onFocus?(self)
        }

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .controlBackgroundColor

        view.frame = NSRect(x: 0, y: 0, width: width, height: 400)
        scrollView.frame = NSRect(x: 0, y: 0, width: width - ColumnResizeHandle.width, height: 400)
        scrollView.autoresizingMask = [.width, .height]
        handle.frame = NSRect(x: width - ColumnResizeHandle.width, y: 0, width: ColumnResizeHandle.width, height: 400)
        handle.autoresizingMask = [.minXMargin, .height]
        view.addSubview(scrollView)
        view.addSubview(handle)
    }

    @objc private func doubleClicked() {
        guard let item = item(at: tableView.clickedRow) else { return }
        onDoubleClick?(self, item)
    }
}

// MARK: - NSTableViewDataSource, NSTableViewDelegate

extension BrowserColumn: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let item = item(at: row) else { return nil }
        let cell = tableView.makeView(withIdentifier: ColumnCellView.identifier, owner: self) as? ColumnCellView
            ?? ColumnCellView(frame: .zero)
        cell.configure(
            name: item.name,
            icon: FilePreviewImages.icon(for: item.url),
            isFolder: item.isBrowsable,
            isDimmed: item.isHidden || cutKeys.contains(Self.key(item.url)),
            font: font)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        onSelectionChange?(self)
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        item(at: row)?.name
    }
}
