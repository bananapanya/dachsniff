import AppKit
import Quartz
import DachsniffCore

/// 컬럼 보기(Miller columns).
///
/// 탐색 모델(자세한 규칙은 `ColumnChain`):
/// - 첫 컬럼은 `rootURL`의 내용, 그 뒤 컬럼은 앞 컬럼에서 고른 폴더의 내용이다. 파일 하나를 고르면 맨 끝에
///   미리보기 컬럼이 붙는다.
/// - 가장 깊은 폴더 컬럼의 폴더(`columnPath`)가 칸의 현재 폴더다. 사용자가 선택으로 이것을 바꾸면
///   `onColumnPathChange`가 불린다. 칸(BrowserViewController)은 이때 이력에 남기고 경로 바만 바꾸며,
///   이 화면을 다시 읽게 하지 않는다(`show(_:)`를 부르지 않는다).
/// - 칸이 다른 곳으로 이동하면(사이드바, 경로 바, 뒤로/앞으로, 위로) `showPath(_:)`를 부른다. 이때는
///   `onColumnPathChange`를 부르지 않는다. 지금 `rootURL`과 같거나 그 아래면 첫 컬럼을 유지하고, 아니면
///   그 폴더가 새 첫 컬럼이 된다.
/// - `select(_:)`(코드에서 고르기)는 폴더를 골라도 다음 컬럼을 열지 않는다(현재 폴더가 바뀌지 않게).
///   "위로" 뒤에 떠나온 폴더나 작업 결과를 표시하는 용도다. 파일이면 미리보기 컬럼은 보여 준다.
///   고른 항목이 더 깊은 컬럼 앞의 컬럼에 있으면 뒤 컬럼이 닫혀 가장 깊은 폴더가 바뀌므로 `onColumnPathChange`로 알린다.
///
/// 칸과의 연결(`PaneContentView`: 여러 항목 선택, 상태를 지키는 갱신, 이름 변경, 잘라내기 표시)은 `+Content.swift`에 있다.
/// 끌어 놓기·이름 변경·잘라내기 표시는 칸이 넘겨 준 `interactions`로 목록·아이콘 보기와 같은 규칙을 따른다.
final class ColumnViewController: NSViewController, ColumnNavigatingView {
    // MARK: - FileBrowsingView

    var onOpen: (([FileItem]) -> Void)?
    var onBack: (() -> Void)?
    var onCancel: (() -> Bool)?
    var onSelectionChange: (() -> Void)?
    /// 컬럼 보기는 화면 안에서 보기 설정을 바꾸지 않는다(계약을 맞추기 위해 둔다).
    var onViewSettingsChange: ((ViewSettings) -> Void)?
    var contextMenu: NSMenu? {
        didSet { columns.forEach { $0.tableView.menu = contextMenu } }
    }

    // MARK: - 추가 콜백

    /// ⌘-더블클릭. 없으면 `onOpen`으로 연다.
    var onOpenInNewTab: (([FileItem]) -> Void)?
    /// 사용자가 선택으로 가장 깊은 폴더를 바꿨을 때. 칸의 현재 폴더·이력을 맞추는 용도.
    var onColumnPathChange: ((URL) -> Void)?
    var onBeforeColumnChange: (() -> Void)?
    /// 컬럼 하나를 읽었을 때(그 컬럼의 폴더).
    var onColumnLoad: ((URL) -> Void)?
    /// 컬럼 테이블을 새로 만들었을 때(끌어 놓기 형식 등록, 이름 바꾸기 준비 등).
    var onColumnTableCreated: ((NSTableView, URL) -> Void)?
    /// 칸의 파일 조작 연결. 모든 컬럼 테이블이 이것으로 끌어 놓기를 하고 잘라낸 항목을 흐리게 그린다.
    let interactions: FileItemInteractions
    /// 검색 결과는 컬럼으로 보여 주지 않으므로(칸이 목록으로 바꾼다) 쓰지 않는다. 계약을 맞추기 위해 둔다.
    var showsItemLocations = false

    // MARK: - 설정

    var sortKey: SortKey = .name { didSet { applySort() } }
    var sortAscending = true { didSet { applySort() } }
    /// 바꾸면 모든 컬럼을 다시 읽는다.
    var showsHiddenFiles = false {
        didSet { if showsHiddenFiles != oldValue { reload() } }
    }
    /// 파일을 골랐을 때 미리보기 컬럼을 보일지("미리보기 표시").
    var showsPreviewColumn = true {
        didSet { if showsPreviewColumn != oldValue { refreshFollowers() } }
    }
    /// 글자 크기(포인트). `ViewSettings.textSize`를 넣는다.
    var textSize: CGFloat = NSFont.systemFontSize {
        didSet { columns.forEach { $0.font = .systemFont(ofSize: textSize) } }
    }
    /// 새 컬럼의 너비. 사용자가 Option-끌기로 모든 컬럼 너비를 바꾸면 이 값도 바뀐다.
    var defaultColumnWidth: CGFloat = 230
    /// 잘라내기로 표시할 항목(흐리게 그린다).
    var cutURLs: Set<URL> = [] {
        didSet {
            let keys = Set(cutURLs.map(BrowserColumn.key))
            columns.forEach { $0.cutKeys = keys }
        }
    }

    // MARK: - 상태

    let loader: BrowserColumn.Loader
    let scrollView = NSScrollView()
    let strip = ColumnStripView()
    let previewService = PreviewService()
    var columns: [BrowserColumn] = []
    var previewColumn: ColumnPreviewView?
    /// 컬럼들이 같이 쓴다. 메뉴가 떠 있는 동안 그 컬럼이 없어져도 대상이 남는다.
    let menuTarget = ContextMenuTarget()
    /// 키 입력을 받는(마지막으로 포커스를 가진) 컬럼.
    var activeIndex = 0
    /// 마지막으로 알린(또는 칸이 정한) 현재 폴더.
    var reportedPath: URL?
    private(set) var rootURL: URL?
    /// 마지막으로 적용한 보기 설정.
    private(set) var viewSettings = ViewSettings(mode: .column)

    static let minColumnWidth: CGFloat = 120
    static let maxColumnWidth: CGFloat = 640

    /// - Parameter loader: 폴더를 읽는 함수. 백그라운드 스레드에서 불린다.
    init(
        loader: @escaping BrowserColumn.Loader = { url, hidden, token in
            try DirectoryLoader().load(url, includeHidden: hidden) { token.isCancelled }
        },
        interactions: FileItemInteractions? = nil
    ) {
        self.loader = loader
        self.interactions = interactions ?? FileItemInteractions()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 외부 인터페이스

    /// 가장 깊은 폴더 컬럼의 폴더(칸의 현재 폴더). 컬럼이 없으면 nil.
    var columnPath: URL? { columns.last?.directory }
    /// 컬럼들의 폴더, 첫 컬럼부터.
    var columnDirectories: [URL] { columns.map(\.directory) }
    var folderError: Error? { columns.last?.loadError }
    /// 컬럼별 테이블, 첫 컬럼부터.
    var tableViews: [NSTableView] { columns.map(\.tableView) }

    func tableView(for directory: URL) -> NSTableView? {
        columns.first { BrowserColumn.key($0.directory) == BrowserColumn.key(directory) }?.tableView
    }

    /// 항목의 셀(이름 바꾸기에 쓴다). 그 항목이 보이는 컬럼에 없으면 nil.
    func cellView(for url: URL) -> NSTableCellView? {
        let parent = BrowserColumn.key(url.deletingLastPathComponent())
        guard let column = columns.first(where: { BrowserColumn.key($0.directory) == parent }),
              let row = column.row(for: url) else { return nil }
        column.tableView.scrollRowToVisible(row)
        return column.tableView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView
    }

    /// `point`(이 컨트롤러의 `view` 좌표) 아래의 컬럼 폴더와 항목. 컬럼의 빈 곳이면 항목은 nil,
    /// 컬럼 밖(미리보기 컬럼, 빈 공간)이면 nil.
    func item(at point: NSPoint) -> (directory: URL, item: FileItem?)? {
        for column in columns where column.view.bounds.contains(column.view.convert(point, from: view)) {
            let inTable = column.tableView.convert(point, from: view)
            return (column.directory, column.item(at: column.tableView.row(at: inTable)))
        }
        return nil
    }

    /// `url` 폴더를 컬럼 줄로 보여 준다. `root`를 주면 그 폴더를 첫 컬럼으로 삼는다(`url`이 그 아래일 때).
    /// `onColumnPathChange`는 부르지 않는다.
    func showPath(_ url: URL, root: URL? = nil) {
        let plan = ColumnChain.plan(showing: url, root: root, currentRoot: rootURL, existing: columnDirectories)
        rootURL = plan.root
        apply(plan)
    }

    /// 칸의 보기 설정 중 컬럼 보기에 해당하는 것(정렬, 글자 크기, 미리보기 컬럼)을 반영한다.
    /// 컬럼 보기에서 `showsPreview`는 "미리보기 컬럼 표시"다(보기 옵션 패널의 표기와 같다).
    func apply(_ settings: ViewSettings) {
        viewSettings = settings
        if sortKey != settings.sortKey { sortKey = settings.sortKey }
        if sortAscending != settings.sortAscending { sortAscending = settings.sortAscending }
        if textSize != CGFloat(settings.textSize) { textSize = CGFloat(settings.textSize) }
        showsPreviewColumn = settings.showsPreview
    }

    /// 모든 컬럼을 다시 읽는다. 선택은 URL로 유지한다.
    func reload() {
        for column in columns {
            column.load(using: loader, includeHidden: showsHiddenFiles)
        }
    }

    // MARK: - FileBrowsingView

    /// 명령의 대상이 되는 컬럼: 키 입력을 받는 컬럼. 거기서 고른 것이 없으면 고른 것이 있는 가장 깊은 컬럼.
    /// 필터가 떠 있으면 필터가 걸린 마지막 컬럼이다.
    private var selectedColumn: BrowserColumn? {
        if let last = columns.last, activeIndex == columns.count - 1 || last.filterBar != nil { return last }
        if columns.indices.contains(activeIndex), columns[activeIndex].tableView.numberOfSelectedRows > 0 { return columns[activeIndex] }
        return columns.last { $0.tableView.numberOfSelectedRows > 0 }
    }

    var selectedItems: [FileItem] { selectedColumn?.selectedItems ?? [] }
    var itemCount: Int { columns.last?.items.count ?? 0 }

    /// 우클릭한 항목이 어느 컬럼의 선택에 들어 있으면 그 컬럼의 선택, 아니면 그 항목만. 메뉴 밖에서는 `selectedItems`.
    var actionItems: [FileItem] {
        guard let clicked = menuTarget.item else { return selectedItems }
        for column in columns {
            let selection = column.selectedItems
            if selection.contains(where: { $0.url.path == clicked.url.path }) { return selection }
        }
        return [clicked]
    }

    var actionItemCount: Int {
        menuTarget.item == nil ? selectedColumn?.tableView.numberOfSelectedRows ?? 0 : actionItems.count
    }

    func focus() {
        let index = min(activeIndex, columns.count - 1)
        guard index >= 0 else { return }
        view.window?.makeFirstResponder(columns[index].tableView)
    }

    func togglePreview() {
        previewService.toggle()
    }

    // MARK: - 뷰 구성

    override func loadView() {
        scrollView.documentView = strip
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.content
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        view = scrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        previewService.urlsProvider = { [weak self] in
            self?.selectedItems.map(\.url) ?? []
        }
        previewService.keyHandler = { [weak self] event in
            self?.forwardPreviewKey(event) ?? false
        }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutColumns()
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

/// 컬럼들을 가로로 늘어놓는 문서 뷰.
final class ColumnStripView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.content.setFill()
        dirtyRect.fill()
    }
}
