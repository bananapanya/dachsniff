import AppKit
import Quartz
import FinderPlusCore

/// 파일 목록 표시, 정렬, 선택.
///
/// 파일 작업은 모른다. 사용자가 이름을 바꾸거나 파일을 끌어 놓으면 콜백으로 알린다.
/// 표 데이터·셀은 `+Table.swift`, 끌어 놓기는 `+DragDrop.swift`, 그 자리 이름 변경은 `+Rename.swift`에 있다.
final class FileListViewController: NSViewController {
    var onOpen: (([FileItem]) -> Void)?
    /// ⌘-더블클릭. 없으면 `onOpen`으로 연다.
    var onOpenInNewTab: (([FileItem]) -> Void)?
    var onBack: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// Esc. 처리했으면 true(검색 닫기). 없거나 false면 기본 동작.
    var onCancel: (() -> Bool)?
    /// 그 자리 이름 변경을 확정했을 때. 이름은 이미 `RenameValidator`로 검사했고 필요한 확인도 받았다.
    var onRename: ((FileItem, String) -> Void)?
    /// 파일을 놓았을 때: 놓은 파일, 넣을 폴더(폴더 행 또는 지금 폴더), 복사·이동.
    var onDropFiles: (([URL], URL, TransferIntent) -> Void)?
    /// 목록에서 끌어 간 항목을 Dock의 휴지통에 놓았을 때(끌기를 시작한 쪽이 휴지통으로 보내야 한다).
    var onDragToTrash: (([URL]) -> Void)?
    /// 목록에서 끌어 간 항목을 다른 앱(Finder 등)이 옮겼을 때. 목록을 다시 읽는 데 쓴다.
    var onDragMovedOutside: (() -> Void)?
    /// 잘라낸(⌘X) 항목인지. 흐리게 그린다.
    var isCut: ((URL) -> Bool)?
    var contextMenu: NSMenu? {
        didSet { tableView.menu = contextMenu }
    }
    /// 지금 보여 주는 폴더. 목록 빈 곳에 놓은 파일이 들어갈 곳이다.
    var folderURL: URL?
    /// 항목마다 있는 폴더를 이름 칸의 도움말로 보여 줄지(검색 결과처럼 여러 폴더의 항목이 섞일 때).
    var showsItemLocations = false

    let tableView = FileTableView()
    let formatter = FileItemFormatter()
    let previewService = PreviewService()
    private(set) var items: [FileItem] = []
    private let layoutStore: ColumnLayoutStore?
    private let initialLayout: ColumnLayout
    private(set) lazy var columns = FileListColumns(tableView: tableView, layout: initialLayout)
    /// `items`가 지금 어떤 정렬로 놓여 있는지. 구성이 바뀔 때 다시 정렬할지 판단한다.
    private var appliedSort: (key: SortKey, ascending: Bool)
    let renameController = FileRenameController()
    /// 이름을 고치는 동안 받은 새 목록. 편집이 끝나면 반영한다(편집 중인 칸이 사라지지 않게).
    var deferredShow: (items: [FileItem], keepingState: Bool)?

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

    /// 목록을 바꾼다. `keepingState`면 같은 폴더를 다시 읽은 것으로 보고 선택과 스크롤 위치를 지킨다.
    func show(_ newItems: [FileItem], keepingState: Bool = false) {
        if renameController.isActive {
            deferredShow = (newItems, keepingState || deferredShow?.keepingState == true)
            return
        }
        let selected = keepingState ? Set(selectedItems.map { $0.url.path }) : []
        let scrollOrigin = tableView.enclosingScrollView?.contentView.bounds.origin
        items = FileItemSorter.sorted(newItems, by: columns.layout.sortKey, ascending: columns.layout.sortAscending)
        appliedSort = (columns.layout.sortKey, columns.layout.sortAscending)
        tableView.reloadData()
        if keepingState {
            let rows = IndexSet(items.indices.filter { selected.contains(items[$0].url.path) })
            tableView.selectRowIndexes(rows, byExtendingSelection: false)
            if let scrollOrigin { tableView.scroll(scrollOrigin) }
        } else {
            tableView.deselectAll(nil)
            if !items.isEmpty {
                tableView.scrollRowToVisible(0)
            }
        }
        previewService.refresh()
    }

    func select(_ url: URL) {
        select([url])
    }

    /// 목록에 있는 항목만 선택하고 첫 항목이 보이게 한다. 하나라도 선택했으면 true.
    @discardableResult
    func select(_ urls: [URL]) -> Bool {
        let wanted = Set(urls.map { $0.standardizedFileURL.path })
        let rows = IndexSet(items.indices.filter { wanted.contains(items[$0].url.standardizedFileURL.path) })
        guard let first = rows.first else { return false }
        tableView.selectRowIndexes(rows, byExtendingSelection: false)
        tableView.scrollRowToVisible(first)
        return true
    }

    func focus() {
        view.window?.makeFirstResponder(tableView)
    }

    func togglePreview() {
        previewService.toggle()
    }

    /// 잘라낸 항목 표시가 바뀌었을 때 보이는 행을 다시 그린다(선택은 그대로).
    func refreshCutState() {
        guard !items.isEmpty else { return }
        let rows = IndexSet(integersIn: 0..<items.count)
        let columns = IndexSet(integersIn: 0..<tableView.numberOfColumns)
        tableView.reloadData(forRowIndexes: rows, columnIndexes: columns)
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
        configureDragAndDrop()
        configureRename()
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
        case .cancel: return onCancel?() ?? false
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

    func item(at row: Int) -> FileItem? {
        items.indices.contains(row) ? items[row] : nil
    }

    func row(of url: URL) -> Int? {
        let key = url.standardizedFileURL.path
        return items.firstIndex { $0.url.standardizedFileURL.path == key }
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
