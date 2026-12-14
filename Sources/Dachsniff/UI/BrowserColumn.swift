import AppKit
import DachsniffCore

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
    /// 처음 읽은 뒤 너비를 내용에 맞출지. 한 번 맞추거나 사용자가 너비를 바꾸면 false.
    var autoSizesWidth = true

    var items: [FileItem] = []
    var unfiltered: [FileItem]?
    weak var filterBar: FolderFilterBar?
    private(set) var isLoaded = false
    private(set) var loadError: Error?

    var onSelectionChange: ((BrowserColumn) -> Void)?
    var onDoubleClick: ((BrowserColumn, FileItem) -> Void)?
    var onKeyCommand: ((BrowserColumn, ColumnKeyCommand) -> Bool)?
    var onFocus: ((BrowserColumn) -> Void)?
    /// 읽기가 끝났을 때(실패 포함). 선택 복원으로 선택이 달라졌으면 `selectionChanged`가 true.
    var onLoad: ((BrowserColumn, _ selectionChanged: Bool) -> Void)?
    /// 칸의 파일 조작 연결(끌어 놓기, 잘라내기 표시, 이름 변경 중 확인). 없으면 끌어 놓기를 하지 않는다.
    weak var interactions: FileItemInteractions? {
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
    /// 선택을 코드로 바꾸는 중(알리지 않는다).
    var isApplyingSelection = false
    /// 이름을 고치는 동안 읽은 결과. 편집이 끝나면 반영한다(편집 중인 칸이 사라지지 않게).
    private var deferredResult: Result<[FileItem], Error>?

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

    /// 이름 편집이 끝난 뒤 미뤄 둔 결과를 반영한다.
    func applyDeferred() {
        guard let result = deferredResult else { return }
        deferredResult = nil
        apply(result)
    }

    /// 읽은 결과를 반영한다. 이미 보여 준 컬럼을 다시 읽은 경우(실시간 갱신, ⌘R) 바뀐 것이 없으면 다시 그리지 않고,
    /// 바뀌었으면 선택(URL로)과 스크롤 위치를 지킨다.
    private func apply(_ result: Result<[FileItem], Error>) {
        if interactions?.isRenaming == true {
            deferredResult = result
            return
        }
        let result = result.map(includingPendingHiddenItems)
        let wasLoaded = isLoaded
        let before = isLoaded ? selectedItems.map { Self.key($0.url) } : pendingSelection.map(Self.key)
        if wasLoaded, loadError == nil, case .success(let loaded) = result,
           ItemListDiff.between(unfiltered ?? items, loaded).isEmpty, !pendingSelectFirst {
            pendingSelection = []
            onLoad?(self, false)
            return
        }
        let scrollOrigin = scrollView.contentView.bounds.origin
        let visible = unfiltered == nil ? nil : items
        switch result {
        case .success(let loaded):
            items = FileItemSorter.sorted(loaded, by: sort.key, ascending: sort.ascending)
            loadError = nil
        case .failure(let error):
            items = []
            loadError = error
        }
        isLoaded = true
        if let visible {
            unfiltered = items
            items = visible
        }
        tableView.reloadData()

        let wanted = pendingSelection
        pendingSelection = []
        setSelection(rows: matchingRows(wanted))
        if pendingSelectFirst, tableView.selectedRowIndexes.isEmpty, !items.isEmpty {
            setSelection(rows: IndexSet(integer: 0))
        }
        let changed = pendingSelectFirst || before != selectedItems.map { Self.key($0.url) }
        pendingSelectFirst = false
        if wasLoaded && !changed {
            tableView.scroll(scrollOrigin)
        } else if let first = tableView.selectedRowIndexes.first {
            tableView.scrollRowToVisible(first)
        }
        onLoad?(self, changed)
    }

    /// 고르려는 항목(다음 컬럼의 폴더)이 숨김이라 목록에 없으면 그 항목만 더한다. 숨김 폴더(예: ~/Library) 안을
    /// 컬럼으로 볼 때 그 폴더가 앞 컬럼에서 골라진 채로 보이게 하기 위해서다(Finder와 같다. 흐리게 그린다).
    private func includingPendingHiddenItems(_ loaded: [FileItem]) -> [FileItem] {
        let present = Set(loaded.map { Self.key($0.url) })
        let directoryKey = Self.key(directory)
        let missing = pendingSelection.filter {
            !present.contains(Self.key($0)) && Self.key($0.deletingLastPathComponent()) == directoryKey
        }
        return loaded + missing.compactMap { DirectoryLoader().item(at: $0) }
    }

    // MARK: - 선택

    /// `notify`가 false면 선택 변경을 알리지 않는다. 읽기 전이면 읽은 뒤 적용한다(이때는 알리지 않는다).
    func select(_ urls: [URL], notify: Bool) {
        guard isLoaded else {
            pendingSelection = urls
            return
        }
        select(rows: matchingRows(urls), notify: notify)
    }

    func select(rows: IndexSet, notify: Bool, scroll: Bool = true) {
        if notify {
            tableView.selectRowIndexes(rows, byExtendingSelection: false)
        } else {
            setSelection(rows: rows)
        }
        if scroll, let first = rows.first {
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
        setSelection(rows: matchingRows(selected))
    }

    func reloadKeepingSelection() {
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
        tableView.backgroundColor = Theme.content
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
        scrollView.backgroundColor = Theme.content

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
