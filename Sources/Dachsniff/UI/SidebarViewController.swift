import AppKit
import DachsniffCore

/// Finder식 사이드바: "즐겨찾기"(순서 변경·추가·제거 가능), "위치"(마운트된 볼륨, 꺼낼 수 있으면 꺼내기 단추),
/// "태그"(색 태그와 사용자 태그. 누르면 그 태그가 붙은 항목을 검색 결과로). 문맥 메뉴는 `+Menu`, 태그 묶음은 `+Tags`에 있다.
///
/// 창에 넣는 쪽이 만든다. 저장소와 볼륨 감시는 앱에 하나만 두고 창마다 같이 넘긴다.
/// ```
/// let favorites = FavoritesStore(fileURL: AppStorage.fileURL("favorites.json"))
/// let volumes = VolumeMonitor()
/// let sidebar = SidebarViewController(favorites: favorites, volumes: volumes)
/// sidebar.onSelect = { url in browser.open(url) }
/// browser.onNavigate = { url in sidebar.showCurrent(url) }
/// ```
final class SidebarViewController: NSViewController {
    /// 사용자가 행을 누르거나 키보드로 옮겼을 때. 사라진 즐겨찾기도 그대로 알린다.
    var onSelect: ((URL) -> Void)?
    /// 메뉴의 "새 탭에서 열기".
    var onOpenInNewTab: ((URL) -> Void)?
    /// 즐겨찾기·볼륨 행 위에 파일을 놓았을 때: 놓은 파일, 그 행의 폴더, 복사·이동.
    var onDropFiles: (([URL], URL, TransferIntent) -> Void)?
    /// 태그 행을 눌렀을 때.
    var onSelectTag: ((FinderTag) -> Void)?

    let favorites: FavoritesStore
    let volumeMonitor: VolumeMonitor

    let outlineView = NSOutlineView()
    let favoritesGroup = SidebarItem(group: .favorites)
    var onShortcut: ((BrowserShortcut) -> Void)?
    let smartGroup = SidebarItem(group: .smartFolders)
    var smartItems: [SidebarItem] = []
    let shortcuts = [BrowserShortcut.recents, .network, .trash].map(SidebarItem.init(shortcut:))
    let locationsGroup = SidebarItem(group: .locations)
    let tagsGroup = SidebarItem(group: .tags)
    private(set) var favoriteItems: [SidebarItem] = []
    private(set) var volumeItems: [SidebarItem] = []
    var tagItems: [SidebarItem] = []
    /// 태그 목록(표준 색 태그 + 사용자 태그)을 주는 곳.
    let tagCenter: TagCenter
    /// 즐겨찾기·볼륨의 이름과 아이콘. 메인 스레드에서 디스크를 읽지 않으려고 백그라운드에서 읽어 둔 것을 쓴다.
    let displayCache: FolderDisplayCache

    /// 창이 알려준 현재 위치. 다시 그릴 때 이 위치의 행을 선택한다.
    private var currentURL: URL?
    /// 코드로 선택을 바꾸는 중에는 `onSelect`를 부르지 않는다.
    private var isApplyingSelection = false
    private var observations: [Observation] = []
    private var activationToken: NSObjectProtocol?
    /// 이름·아이콘이 읽힐 때마다 다시 그리지 않고 한 번에 모아 그린다.
    private var isDisplayReloadScheduled = false

    init(favorites: FavoritesStore, volumes: VolumeMonitor, tags: TagCenter = .shared, displayCache: FolderDisplayCache = .shared) {
        self.favorites = favorites
        self.volumeMonitor = volumes
        self.tagCenter = tags
        self.displayCache = displayCache
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    deinit {
        if let activationToken {
            NotificationCenter.default.removeObserver(activationToken)
        }
    }

    // MARK: - 외부 인터페이스

    /// 현재 위치와 같은 행을 선택한다. 맞는 행이 없으면 선택을 지운다. `onSelect`는 부르지 않는다.
    func showCurrent(_ url: URL?) {
        currentURL = url
        applyCurrentSelection()
    }

    /// 폴더를 즐겨찾기 끝에 넣는다. 폴더가 아니거나 이미 있으면 false.
    @discardableResult
    func addFavorite(_ url: URL) -> Bool {
        favorites.add(url)
    }

    // MARK: - 뷰 구성

    override func loadView() {
        let background = SidebarBackgroundView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))

        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: background.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])
        view = background
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureOutline()
        configureDragAndDrop()
        observeChanges()
        reloadAll()
    }

    private func configureOutline() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SidebarColumn"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.selectionHighlightStyle = .none
        outlineView.rowSizeStyle = .default
        outlineView.floatsGroupRows = false
        outlineView.indentationPerLevel = 0
        outlineView.backgroundColor = .clear
        outlineView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outlineView.allowsEmptySelection = true
        outlineView.allowsMultipleSelection = false
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.action = #selector(rowClicked(_:))
        outlineView.setAccessibilityLabel("사이드바")

        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu
    }

    private func observeChanges() {
        observations = [
            BrowserLibrary.shared.observeSmartFolders { [weak self] in self?.reloadAll() },
            favorites.observe { [weak self] _ in self?.reloadAll() },
            volumeMonitor.observe { [weak self] _ in self?.reloadAll() },
            tagCenter.customTags.observe { [weak self] _ in self?.reloadAll() },
            displayCache.observe { [weak self] path in self?.displayInfoDidChange(path) },
        ]
        // 앱으로 돌아왔을 때 즐겨찾기 폴더가 사라졌거나 다시 생겼는지 반영한다(백그라운드에서 읽고, 바뀌면 다시 그린다).
        activationToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.displayCache.refresh(self.favorites.items)
        }
    }

    /// 저장소와 볼륨 목록에서 행을 다시 만든다. 묶음은 늘 펼친다.
    /// 이름·아이콘은 캐시에 있는 것만 쓰고, 없으면 자리 표시로 그린 뒤 읽히면 다시 그린다.
    func reloadAll() {
        let favoriteURLs = favorites.items
        let volumes = volumeMonitor.volumes
        displayCache.prefetch(favoriteURLs + volumes.map(\.url))
        favoriteItems = favoriteURLs.map { SidebarItem(favorite: $0, info: displayCache.info(for: $0)) }
        volumeItems = volumes.map { SidebarItem(volume: $0, info: displayCache.info(for: $0.url)) }
        smartItems = BrowserLibrary.shared.smartFolders.map { SidebarItem(shortcut: .smart($0)) }
        tagItems = makeTagItems()
        guard isViewLoaded else { return }
        outlineView.reloadData()
        outlineView.expandItem(favoritesGroup)
        outlineView.expandItem(locationsGroup)
        if !smartItems.isEmpty { outlineView.expandItem(smartGroup) }
        outlineView.expandItem(tagsGroup)
        applyCurrentSelection()
    }

    /// 이 사이드바의 행이면 다음 차례에 한 번 다시 그린다.
    private func displayInfoDidChange(_ path: String) {
        guard !isDisplayReloadScheduled, (favoriteItems + volumeItems).contains(where: { $0.pathKey == path }) else { return }
        isDisplayReloadScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isDisplayReloadScheduled = false
            self.reloadAll()
        }
    }

    // MARK: - 선택

    /// 현재 위치의 행을 선택한다. 즐겨찾기를 볼륨보다 먼저 찾는다.
    func applyCurrentSelection() {
        guard isViewLoaded else { return }
        let key = currentURL?.standardizedFileURL.path
        let match = key.flatMap { key in (favoriteItems + volumeItems).first { $0.pathKey == key } }
        let row = match.map { outlineView.row(forItem: $0) } ?? -1

        isApplyingSelection = true
        defer { isApplyingSelection = false }
        if row >= 0 {
            outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            outlineView.scrollRowToVisible(row)
        } else {
            outlineView.deselectAll(nil)
        }
    }

    /// 마우스 클릭. 이미 선택된 행을 다시 눌러도 알린다.
    @objc private func rowClicked(_ sender: Any?) {
        guard let item = item(atRow: outlineView.clickedRow) else { return }
        open(item)
    }

    /// 행을 골랐을 때: 폴더·볼륨은 그곳으로, 태그는 그 태그가 붙은 항목으로.
    func open(_ item: SidebarItem) {
        if case .shortcut(let shortcut) = item.kind {
            onShortcut?(shortcut)
        } else if let tag = item.tag {
            onSelectTag?(tag)
        } else if let url = item.url {
            onSelect?(url)
        }
    }

    func item(atRow row: Int) -> SidebarItem? {
        guard row >= 0 else { return nil }
        return outlineView.item(atRow: row) as? SidebarItem
    }
}

// MARK: - NSOutlineViewDelegate

extension SidebarViewController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        if item.isGroup {
            let cell = outlineView.makeView(withIdentifier: SidebarCellFactory.headerIdentifier, owner: self) as? SidebarHeaderCell
                ?? SidebarCellFactory.makeHeaderCell()
            cell.heading.stringValue = item.title
            return cell
        }
        let cell = item.ejectableVolume != nil ? dequeueEjectableCell() : dequeueItemCell()
        cell.textField?.stringValue = item.title
        cell.showIcon(for: item)
        cell.alphaValue = item.isMissing ? 0.45 : 1
        cell.toolTip = item.toolTip
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        guard let item = item as? SidebarItem, !item.isGroup else { return nil }
        return SidebarRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? SidebarItem)?.isGroup ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        !((item as? SidebarItem)?.isGroup ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
        false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
        false
    }

    func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?, item: Any) -> String? {
        guard let item = item as? SidebarItem, !item.isGroup else { return nil }
        return item.title
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        // 마우스로 바뀐 선택은 `rowClicked`에서 알린다. 여기서는 키보드 이동만 알린다.
        if let event = NSApp.currentEvent, Self.mouseEvents.contains(event.type) { return }
        guard let item = item(atRow: outlineView.selectedRow) else { return }
        open(item)
    }

    private static let mouseEvents: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]

    private func dequeueEjectableCell() -> SidebarEjectableCell {
        let cell = outlineView.makeView(withIdentifier: SidebarCellFactory.ejectableIdentifier, owner: self) as? SidebarEjectableCell
            ?? SidebarCellFactory.makeEjectableCell()
        cell.ejectButton.target = self
        cell.ejectButton.action = #selector(ejectButtonClicked(_:))
        return cell
    }

    private func dequeueItemCell() -> SidebarItemCell {
        outlineView.makeView(withIdentifier: SidebarCellFactory.itemIdentifier, owner: self) as? SidebarItemCell
            ?? SidebarCellFactory.makeItemCell()
    }
}
