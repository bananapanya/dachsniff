import AppKit
import Quartz
import DachsniffCore

/// 아이콘·갤러리 보기의 공통 부분: 항목과 구간, 선택, 키보드, 문맥 메뉴, Quick Look, 썸네일 수명, 잘라내기 표시.
///
/// 배치와 칸 모양은 하위 클래스가 정한다(`itemStyle`, `makeSections`, `navigationColumns`, `viewSettingsDidChange`).
/// 데이터 소스·delegate는 `+DataSource`, 키 입력은 `+Keyboard`, 위치 조회는 `+Geometry`,
/// 항목 갱신은 `+Update`, 끌어 놓기는 `+DragDrop`, 그 자리 이름 변경은 `+Rename`에 있다.
class FileCollectionController: NSViewController, PaneContentView, FileCollectionBrowsing {
    var onOpen: (([FileItem]) -> Void)?
    var onOpenInNewTab: (([FileItem]) -> Void)?
    var onBack: (() -> Void)?
    var onCancel: (() -> Bool)?
    var onSelectionChange: (() -> Void)?
    var onViewSettingsChange: ((ViewSettings) -> Void)?
    var contextMenu: NSMenu? { didSet { collectionView.menu = contextMenu } }
    weak var dragDropDelegate: NSCollectionViewDelegate?
    var cutURLs: Set<URL> = [] {
        didSet {
            cutPaths = Set(cutURLs.map(Self.pathKey))
            refreshVisibleItems(fully: false)
        }
    }
    let interactions: FileItemInteractions
    /// 항목마다 있는 폴더를 칸의 도움말로 보여 줄지(검색 결과).
    var showsItemLocations = false

    let collectionView = FileCollectionView()
    let scrollView = NSScrollView()
    let thumbnails: ThumbnailCache
    let previewService = PreviewService()
    private(set) var viewSettings: ViewSettings
    var sections: [ItemSection] = []
    /// 화살표 이동의 기준(마지막으로 옮겨 가거나 클릭한 항목).
    var cursor: IndexPath?
    var typeSelectBuffer = TypeSelectBuffer()

    /// 받은 항목(정렬 전).
    var allItems: [FileItem] = []
    weak var filterBar: FolderFilterBar?
    var cutPaths: Set<String> = []
    var indexByPath: [String: IndexPath] = [:]
    /// 표시 순서대로의 위치. type-select에 쓴다.
    var displayOrder: [IndexPath] = []
    /// 이름을 고치는 동안 받은 새 목록. 편집이 끝나면 반영한다.
    var deferredShow: (items: [FileItem], keepingState: Bool)?
    /// 이름 편집 입력란(아이콘 보기는 칸 이름 위에 얹는다).
    var renameField: NSTextField?
    /// 끌어 놓기를 `interactions`로 잇는 기본 처리기(`dragDropDelegate`를 따로 정하지 않았을 때).
    lazy var defaultDragDrop = CollectionDragDropHandler(controller: self)
    private var themeObservation: NotificationObservation?

    init(settings: ViewSettings = .standard, thumbnails: ThumbnailCache = .shared,
         interactions: FileItemInteractions? = nil) {
        viewSettings = settings
        self.thumbnails = thumbnails
        self.interactions = interactions ?? FileItemInteractions()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 하위 클래스가 정하는 것

    /// 칸의 치수.
    var itemStyle: FileIconStyle { .icon(size: viewSettings.iconSize, textSize: viewSettings.textSize) }
    /// 컬렉션 뷰의 배치. `viewDidLoad`에서 한 번 부른다.
    func makeCollectionLayout() -> NSCollectionViewLayout { NSCollectionViewFlowLayout() }
    /// 위/아래 화살표가 건너뛸 열 수.
    var navigationColumns: Int { 1 }
    func makeSections(_ items: [FileItem]) -> [ItemSection] {
        ItemGrouper.sections(for: items, grouping: viewSettings.grouping,
                             sortKey: viewSettings.sortKey, ascending: viewSettings.sortAscending)
    }
    /// `apply` 뒤에 불린다. 정렬·그룹 변경은 이미 반영된 뒤다.
    func viewSettingsDidChange(from old: ViewSettings) {}
    /// 선택이 바뀔 때마다(사용자·프로그램 모두) `onSelectionChange`보다 먼저 불린다.
    func selectionDidChange() {}
    /// `show`로 항목을 새로 받은 뒤.
    func itemsDidLoad() {}
    /// 장식(태그·iCloud)이 바뀐 뒤(갤러리가 큰 미리보기 아래 장식을 고치는 데 쓴다).
    func decorationsDidChange(_ keys: Set<String>) {}
    /// 그 자리 이름 변경에 쓸 입력란. 기본은 칸 이름 자리에 얹는 입력란(`+Rename`).
    func renameField(for file: FileItem) -> NSTextField? { overlayRenameField(for: file) }
    /// 이름 변경이 끝났을 때 입력란을 거둔다.
    func renameFieldDidEnd() { removeOverlayRenameField() }

    // MARK: - 뷰 구성

    override func loadView() {
        configureScrollView()
        view = scrollView
    }

    /// 스크롤 뷰와 컬렉션 뷰를 묶는다. `loadView`를 바꾸는 하위 클래스도 부른다.
    func configureScrollView() {
        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.content
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // 배치는 등록·데이터 소스보다 먼저 정한다(배치가 없으면 컬렉션 뷰가 옛 방식으로 동작해 등록이 무시된다).
        collectionView.collectionViewLayout = makeCollectionLayout()
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        // 컬렉션 뷰는 바탕색을 레이어에 넣어 두므로 테마가 바뀌면 다시 넣는다.
        collectionView.backgroundColors = [Theme.content]
        themeObservation = NotificationObservation(name: ThemeManager.didChangeNotification, object: nil) { [weak self] in
            self?.collectionView.backgroundColors = [Theme.content]
        }
        collectionView.register(FileIconItem.self, forItemWithIdentifier: FileIconItem.identifier)
        collectionView.dataSource = self
        collectionView.delegate = self
        bindCollectionView()
        configurePreview()
        if dragDropDelegate == nil {
            dragDropDelegate = defaultDragDrop
            defaultDragDrop.register()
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

    // MARK: - FileBrowsingView

    var itemCount: Int { displayOrder.count }

    var items: [FileItem] { displayOrder.compactMap(item(at:)) }

    var selectedItems: [FileItem] {
        collectionView.selectionIndexPaths.sorted().compactMap(item(at:))
    }

    private var unselectedClick: FileItem? {
        guard let target = collectionView.menuTargetIndexPath,
              !collectionView.selectionIndexPaths.contains(target) else { return nil }
        return item(at: target)
    }

    var actionItems: [FileItem] { unselectedClick.map { [$0] } ?? selectedItems }
    var actionItemCount: Int { unselectedClick == nil ? collectionView.selectionIndexPaths.count : 1 }

    func focus() {
        view.window?.makeFirstResponder(collectionView)
    }

    func togglePreview() {
        previewService.toggle()
    }

    // MARK: - ViewSettingsApplying

    func apply(_ settings: ViewSettings) {
        let old = viewSettings
        guard settings != old else { return }
        viewSettings = settings
        if old.sortKey != settings.sortKey || old.sortAscending != settings.sortAscending
            || old.grouping != settings.grouping {
            filterBar?.invalidateOrder()
            regroupKeepingSelection()
        }
        viewSettingsDidChange(from: old)
    }

    /// 화면 안 조작으로 설정을 바꾼다. `finished`면 `onViewSettingsChange`로 알린다(제스처 끝).
    func applyFromUser(_ settings: ViewSettings, finished: Bool) {
        apply(settings)
        if finished { onViewSettingsChange?(viewSettings) }
    }

    // MARK: - FileCollectionBrowsing

    func item(at indexPath: IndexPath) -> FileItem? {
        guard sections.indices.contains(indexPath.section) else { return nil }
        let items = sections[indexPath.section].items
        return items.indices.contains(indexPath.item) ? items[indexPath.item] : nil
    }

    func indexPath(for url: URL) -> IndexPath? {
        indexByPath[Self.pathKey(url)]
    }

    // MARK: - 선택

    /// 선택을 바꾸고 알린다. `scroll`이면 `cursor` 항목이 보이게 스크롤한다.
    func setSelection(_ paths: Set<IndexPath>, cursor: IndexPath?, scroll: Bool) {
        collectionView.selectionIndexPaths = paths
        self.cursor = cursor
        if scroll, let cursor { scrollToVisible(cursor) }
        selectionChanged()
    }

    func selectionChanged() {
        previewService.refresh()
        selectionDidChange()
        onSelectionChange?()
    }

    // MARK: - 칸 구성

    func isDimmed(_ file: FileItem) -> Bool {
        file.isHidden || cutPaths.contains(Self.pathKey(file.url)) || interactions.isCut(file.url)
    }

    var backingScale: CGFloat {
        view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// 칸에 항목을 채운다. 캐시에 있는 이미지(없으면 아이콘)를 바로 넣고, 필요하면 썸네일을 요청한다.
    func configure(_ cell: FileIconItem, with file: FileItem) {
        let style = itemStyle, scale = backingScale
        let (image, isFinal) = thumbnails.image(for: file, pointSize: style.iconSize, scale: scale)
        cell.configure(file, style: style, image: image, isDimmed: isDimmed(file), isEmphasized: collectionView.isEmphasized)
        cell.setMenuTarget(collectionView.menuTargetIndexPath.map { item(at: $0) == file } ?? false)
        cell.view.toolTip = showsItemLocations ? file.url.deletingLastPathComponent().path : nil
        // 이름을 그리지 않는 칸(갤러리의 필름 띠)에는 장식을 붙이지 않는다.
        cell.setDecoration(style.labelLines > 0 ? interactions.decorations.decoration(for: file.url) : nil)
        guard !isFinal else {
            cell.thumbnailRequest = nil
            return
        }
        cell.thumbnailRequest = thumbnails.requestThumbnail(for: file, pointSize: style.iconSize, scale: scale) { [weak cell] image in
            guard let cell, cell.file?.url == file.url else { return }
            cell.setImage(image)
        }
    }

    /// 보이는 칸을 다시 그린다. `fully`면 크기·이미지까지, 아니면 흐림·강조만.
    func refreshVisibleItems(fully: Bool) {
        let emphasized = collectionView.isEmphasized
        for visible in collectionView.visibleItems() {
            guard let cell = visible as? FileIconItem, let path = collectionView.indexPath(for: visible),
                  let file = item(at: path) else { continue }
            if fully {
                configure(cell, with: file)
            } else {
                cell.setDimmed(isDimmed(file))
                cell.setEmphasized(emphasized)
            }
        }
    }

    // MARK: - 내부

    private func bindCollectionView() {
        collectionView.onKeyCommand = { [weak self] command in self?.handle(command) ?? false }
        collectionView.onArrow = { [weak self] direction, extending in
            self?.moveSelection(direction, extending: extending) ?? false
        }
        collectionView.onTypeSelect = { [weak self] text in self?.typeSelect(text) ?? false }
        collectionView.onDoubleClick = { [weak self] path, commandHeld in self?.open(at: path, commandHeld: commandHeld) }
        collectionView.onEmphasisChange = { [weak self] in self?.refreshVisibleItems(fully: false) }
        collectionView.onBackingScaleChange = { [weak self] in self?.refreshVisibleItems(fully: true) }
        collectionView.onMenuTargetChange = { [weak self] target in self?.showMenuTarget(target) }
    }

    private func showMenuTarget(_ target: IndexPath?) {
        for visible in collectionView.visibleItems() {
            guard let cell = visible as? FileIconItem else { continue }
            cell.setMenuTarget(target != nil && collectionView.indexPath(for: visible) == target)
        }
    }

    static func pathKey(_ url: URL) -> String {
        url.standardizedFileURL.path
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
