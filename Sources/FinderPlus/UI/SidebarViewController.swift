import AppKit
import FinderPlusCore

/// Finder식 사이드바: "즐겨찾기"(순서 변경·추가·제거 가능)와 "위치"(마운트된 볼륨).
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

    let favorites: FavoritesStore
    let volumeMonitor: VolumeMonitor

    let outlineView = NSOutlineView()
    let favoritesGroup = SidebarItem(group: .favorites)
    let locationsGroup = SidebarItem(group: .locations)
    private(set) var favoriteItems: [SidebarItem] = []
    private var volumeItems: [SidebarItem] = []

    /// 창이 알려준 현재 위치. 다시 그릴 때 이 위치의 행을 선택한다.
    private var currentURL: URL?
    /// 코드로 선택을 바꾸는 중에는 `onSelect`를 부르지 않는다.
    private var isApplyingSelection = false
    private var observations: [Observation] = []
    private var activationToken: NSObjectProtocol?

    init(favorites: FavoritesStore, volumes: VolumeMonitor) {
        self.favorites = favorites
        self.volumeMonitor = volumes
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
        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
        background.material = .sidebar
        background.blendingMode = .behindWindow
        background.state = .followsWindowActiveState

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
            favorites.observe { [weak self] _ in self?.reloadAll() },
            volumeMonitor.observe { [weak self] _ in self?.reloadAll() },
        ]
        // 앱으로 돌아왔을 때 즐겨찾기 폴더가 사라졌거나 다시 생겼는지 반영한다.
        activationToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reloadAll()
        }
    }

    /// 저장소와 볼륨 목록에서 행을 다시 만든다. 묶음은 늘 펼친다.
    func reloadAll() {
        favoriteItems = favorites.items.map(SidebarItem.init(favorite:))
        volumeItems = volumeMonitor.volumes.map(SidebarItem.init(volume:))
        guard isViewLoaded else { return }
        outlineView.reloadData()
        outlineView.expandItem(favoritesGroup)
        outlineView.expandItem(locationsGroup)
        applyCurrentSelection()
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
        guard let url = item(atRow: outlineView.clickedRow)?.url else { return }
        onSelect?(url)
    }

    func item(atRow row: Int) -> SidebarItem? {
        guard row >= 0 else { return nil }
        return outlineView.item(atRow: row) as? SidebarItem
    }

    private func children(of item: Any?) -> [SidebarItem] {
        guard let item = item as? SidebarItem else { return [favoritesGroup, locationsGroup] }
        if item === favoritesGroup { return favoriteItems }
        if item === locationsGroup { return volumeItems }
        return []
    }

    // MARK: - 메뉴 동작

    @objc private func openInNewTab(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        onOpenInNewTab?(url)
    }

    @objc private func removeFavorite(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        favorites.remove(url)
    }
}

// MARK: - NSOutlineViewDataSource

extension SidebarViewController: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? SidebarItem)?.isGroup ?? false
    }
}

// MARK: - NSOutlineViewDelegate

extension SidebarViewController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        let cell = item.isGroup ? dequeueHeaderCell() : dequeueItemCell()
        cell.textField?.stringValue = item.title
        cell.imageView?.image = item.icon
        cell.alphaValue = item.isMissing ? 0.45 : 1
        cell.toolTip = item.toolTip
        return cell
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
        guard let url = item(atRow: outlineView.selectedRow)?.url else { return }
        onSelect?(url)
    }

    private static let mouseEvents: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]

    private func dequeueHeaderCell() -> NSTableCellView {
        outlineView.makeView(withIdentifier: SidebarCellFactory.headerIdentifier, owner: self) as? NSTableCellView
            ?? SidebarCellFactory.makeHeaderCell()
    }

    private func dequeueItemCell() -> NSTableCellView {
        outlineView.makeView(withIdentifier: SidebarCellFactory.itemIdentifier, owner: self) as? NSTableCellView
            ?? SidebarCellFactory.makeItemCell()
    }
}

// MARK: - NSMenuDelegate

extension SidebarViewController: NSMenuDelegate {
    /// 우클릭한 행에 맞춰 메뉴를 만든다. 묶음이나 빈 곳이면 메뉴가 비어 뜨지 않는다.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let item = item(atRow: outlineView.clickedRow), let url = item.url else { return }

        menu.addItem(makeMenuItem("새 탭에서 열기", action: #selector(openInNewTab(_:)), url: url))
        if item.isFavorite {
            menu.addItem(makeMenuItem("즐겨찾기에서 제거", action: #selector(removeFavorite(_:)), url: url))
        }
    }

    private func makeMenuItem(_ title: String, action: Selector, url: URL) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.representedObject = url
        return menuItem
    }
}
