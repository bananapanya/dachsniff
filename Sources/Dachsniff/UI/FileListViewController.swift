import AppKit
import Quartz
import DachsniffCore

/// 목록 보기: 파일 목록 표시, 정렬, 그룹(구간 머리글 줄), 선택.
///
/// 파일 작업은 모른다. 끌기·놓기·이름 변경·잘라내기 표시는 칸이 넘겨 준 `interactions`로 한다.
/// 표 데이터·셀은 `+Table.swift`, 목록 갱신과 보기 설정은 `+Update.swift`, 끌어 놓기는 `+DragDrop.swift`,
/// 그 자리 이름 변경은 `+Rename.swift`에 있다.
final class FileListViewController: NSViewController, PaneContentView {
    var onOpen: (([FileItem]) -> Void)?
    var onOpenInNewTab: (([FileItem]) -> Void)?
    var onBack: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var onCancel: (() -> Bool)?
    /// 사용자가 헤더에서 정렬·컬럼 표시·순서·너비를 바꿨을 때. 너비처럼 잇따르는 변경은 모아서 알린다.
    var onViewSettingsChange: ((ViewSettings) -> Void)?
    var contextMenu: NSMenu? {
        didSet { tableView.menu = contextMenu }
    }
    let interactions: FileItemInteractions
    /// 항목마다 있는 폴더를 이름 칸의 도움말로 보여 줄지(검색 결과처럼 여러 폴더의 항목이 섞일 때).
    var showsItemLocations = false

    let tableView = FileTableView()
    let formatter = FileItemFormatter()
    let previewService = PreviewService()
    /// 표의 줄(그룹이면 머리글 줄 포함).
    var rows = SectionedRows()
    var expandedContents: [URL: [FileItem]] = [:]
    var expandedSizePaths: [URL: String] = [:]
    var childRequests: [URL: UUID] = [:]
    var restorationAttempts: Set<URL> = []
    var folderSizeTable: (() -> FolderSizeTable?)?
    var onTreeChange: (() -> Void)?
    var sizeRequest: (id: UUID, item: FileItem, task: FolderSizeTask)?
    var onMeasuredSize: ((FileItem, Int64) -> Void)?
    var onSizeFailure: ((String) -> Void)?
    var onTreeError: ((Error) -> Void)?
    var deferredTreeRefresh = false
    /// 받은 항목(정렬 전). 정렬·그룹이 바뀌면 이것으로 줄을 다시 만든다.
    var sourceItems: [FileItem] = []
    weak var filterBar: FolderFilterBar?
    var viewSettings: ViewSettings
    private(set) lazy var columns = FileListColumns(tableView: tableView, layout: viewSettings.listColumns)
    /// 이름을 고치는 동안 받은 새 목록. 편집이 끝나면 반영한다(편집 중인 칸이 사라지지 않게).
    var deferredShow: (items: [FileItem], keepingState: Bool)?
    /// 헤더에서 잇따라 바뀌는 너비를 모아 알린다.
    let layoutReport = Debouncer(delay: 0.3)
    /// 같은 폴더를 다시 받았을 때 어떻게 그렸는지(스냅샷 시나리오가 실시간 갱신을 확인하는 데 쓴다).
    var refreshCounts = (unchanged: 0, rowUpdates: 0, reloads: 0)

    init(settings: ViewSettings = .standard, interactions: FileItemInteractions? = nil) {
        viewSettings = settings
        self.interactions = interactions ?? FileItemInteractions()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit { sizeRequest?.task.cancel() }

    // MARK: - 조회

    var items: [FileItem] { rows.items }

    var itemCount: Int { rows.items.count }

    var selectedItems: [FileItem] {
        tableView.selectedRowIndexes.compactMap { item(at: $0) }
    }

    private var unselectedClick: FileItem? {
        let row = tableView.clickedRow
        guard row >= 0, !tableView.isRowSelected(row) else { return nil }
        return item(at: row)
    }

    var actionItems: [FileItem] { unselectedClick.map { [$0] } ?? selectedItems }
    var actionItemCount: Int { unselectedClick == nil ? tableView.numberOfSelectedRows : 1 }

    func item(at row: Int) -> FileItem? {
        rows.item(at: row)
    }

    func row(of url: URL) -> Int? {
        rows.row(of: url)
    }

    // MARK: - 선택과 포커스

    /// 목록에 있는 항목만 선택하고 첫 항목이 보이게 한다. 하나라도 선택했으면 true.
    @discardableResult
    func select(_ urls: [URL]) -> Bool {
        let selection = IndexSet(urls.compactMap(row(of:)))
        guard let first = selection.first else { return false }
        tableView.selectRowIndexes(selection, byExtendingSelection: false)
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
        guard rows.count > 0 else { return }
        let rowIndexes = IndexSet(integersIn: 0..<rows.count)
        let columnIndexes = IndexSet(integersIn: 0..<tableView.numberOfColumns)
        tableView.reloadData(forRowIndexes: rowIndexes, columnIndexes: columnIndexes)
    }

    // MARK: - 뷰 구성

    override func loadView() {
        let scrollView = FileTableScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.backgroundColor = Theme.content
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
        tableView.headerView = FileTableHeaderView()
        tableView.style = .inset
        tableView.backgroundColor = Theme.content
        tableView.intercellSpacing = NSSize(width: 8, height: tableView.intercellSpacing.height)
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        columns.apply(viewSettings.listColumns, sort: (viewSettings.sortKey, viewSettings.sortAscending))
        columns.onUserChange = { [weak self] layout in
            self?.userChangedLayout(layout)
        }
        tableView.rowHeight = Self.rowHeight(forTextSize: viewSettings.textSize)
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.target = self
        tableView.doubleAction = #selector(openClickedRow)
        tableView.onTreeKey = { [weak self] right in self?.handleTreeKey(right: right) ?? false }
        tableView.onKeyCommand = { [weak self] command in
            self?.handle(command) ?? false
        }
    }

    private func configurePreview() {
        previewService.urlsProvider = { [weak self] in
            self?.selectedItems.map(\.url) ?? []
        }
        previewService.keyHandler = { [weak self] event in
            self?.forwardPreviewKey(event) ?? false
        }
    }

    /// 목록 글자는 보기 설정의 글자 크기보다 1포인트 크다(Finder의 기본값이 아이콘 12, 목록 13인 것과 맞춘다).
    var listFont: NSFont { .systemFont(ofSize: CGFloat(viewSettings.textSize + 1)) }

    static func rowHeight(forTextSize size: Int) -> CGFloat {
        max(22, CGFloat(size) + 10)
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
        case .open:
            let items = selectedItems
            if !items.isEmpty { onOpen?(items) }
        case .preview: previewService.toggle()
        case .back: onBack?()
        case .cancel: return cancelSizeRequest() || (onCancel?() ?? false)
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
