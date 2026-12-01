import AppKit
import DachsniffCore

/// 탐색 창 하나. 이 창의 `PaneLayout`을 갖고 있는 유일한 곳이다.
///
/// 흐름: 사용자 동작 → `update`로 모델을 바꿈 → `PaneAreaViewController.render`가 뷰를 모델에 맞춤.
/// 메뉴 명령은 `BrowserWindowController+Commands.swift`, 활성 칸 추적은 `+Focus.swift`,
/// 탭·사이드바에 파일을 놓는 처리는 `+FileDrop.swift`에 있다.
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    private static let defaultContentSize = NSSize(width: 1100, height: 680)

    /// 저장할 상태(레이아웃, 사이드바, 창 위치)가 바뀌었을 때.
    var onStateChange: (() -> Void)?
    /// 창이 닫힐 때.
    var onClose: ((BrowserWindowController) -> Void)?

    private(set) var layout: PaneLayout
    let favorites: FavoritesStore
    /// 앱 전체의 파일 작업 창구. 탐색 화면마다 넘긴다.
    let fileOperations: FileOperationCoordinator
    /// 앱 전체의 퀵서치 색인. 탐색 화면마다 넘겨 칸 안 검색(⌘F)이 쓴다. 없으면 Spotlight만 쓴다.
    let searchIndex: SearchIndexService?
    let sidebar: SidebarViewController
    let paneArea: PaneAreaViewController
    let splitController: WindowSplitViewController

    private var isRendering = false
    private var needsRenderAgain = false
    /// 창 제목(폴더 표시 이름)이 늦게 읽히면 다시 맞춘다.
    private var titleObservation: Observation?

    init(
        state: WindowState,
        favorites: FavoritesStore,
        volumes: VolumeMonitor,
        fileOperations: FileOperationCoordinator,
        searchIndex: SearchIndexService? = nil
    ) {
        layout = state.layout
        self.favorites = favorites
        self.fileOperations = fileOperations
        self.searchIndex = searchIndex
        let sidebar = SidebarViewController(favorites: favorites, volumes: volumes)
        let paneArea = PaneAreaViewController()
        self.sidebar = sidebar
        self.paneArea = paneArea
        splitController = WindowSplitViewController(
            sidebar: sidebar,
            content: paneArea,
            sidebarWidth: state.sidebarWidth.map { CGFloat($0) },
            isSidebarVisible: state.isSidebarVisible
        )

        let window = BrowserWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // 제목 줄을 따로 두지 않는다. 폴더 이름은 탭과 경로 줄에 이미 있어서, 사이드바를 창 맨 위까지 올리고
        // 칸의 탭 막대를 제목 줄 자리에 둔다(Finder·Safari와 같다). 제목은 윈도우 메뉴·Mission Control에 쓰도록 그대로 정한다.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        super.init(window: window)

        window.delegate = self
        titleObservation = FolderDisplayCache.shared.observe { [weak self] path in
            guard let self, FolderDisplayCache.matches(path, self.layout.activeTab.url) else { return }
            self.window?.title = FolderDisplayCache.shared.name(for: self.layout.activeTab.url)
        }
        bindPaneArea()
        bindSidebar()
        bindFileDrops()
        bindWindow(window)
        window.contentViewController = splitController
        window.setContentSize(Self.defaultContentSize)
        window.minSize = NSSize(width: 600, height: 360)
        placeWindow(window, frame: state.frame)
        modelDidChange()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    // MARK: - 상태

    /// 저장할 창 상태.
    var state: WindowState {
        WindowState(
            layout: layout,
            sidebarWidth: Double(splitController.sidebarWidth),
            isSidebarVisible: splitController.isSidebarVisible,
            frame: window.map { WindowFrame(x: $0.frame.minX, y: $0.frame.minY, width: $0.frame.width, height: $0.frame.height) }
        )
    }

    /// 활성 칸의 선택된 탭의 탐색 화면.
    var activeBrowser: BrowserViewController? {
        paneArea.browser(forTab: layout.activeTab.id)
    }

    /// 모델을 바꾸고 화면을 맞춘다. 모든 레이아웃 변경은 여기를 거친다.
    @discardableResult
    func update<T>(_ body: (inout PaneLayout) -> T) -> T {
        let result = body(&layout)
        modelDidChange()
        return result
    }

    /// 그리는 중에 모델이 또 바뀌면(탐색 화면이 처음 뜨며 위치를 알릴 때) 끝난 뒤 한 번 더 그린다.
    private func modelDidChange() {
        guard !isRendering else {
            needsRenderAgain = true
            return
        }
        isRendering = true
        repeat {
            needsRenderAgain = false
            paneArea.render(layout)
            updateChrome()
        } while needsRenderAgain
        isRendering = false
        restoreFocusIfLost()
        if window?.isKeyWindow == true {
            ViewOptionsCoordinator.shared.activeBrowserDidChange(activeBrowser)
        }
        onStateChange?()
    }

    /// 창 제목과 사이드바 강조를 활성 칸의 선택된 탭에 맞춘다.
    private func updateChrome() {
        let url = layout.activeTab.url
        // 표시 이름은 디스크 읽기라 백그라운드에서 읽은 것을 쓴다(`titleObservation`이 늦게 온 이름을 넣는다).
        window?.title = FolderDisplayCache.shared.name(for: url)
        window?.representedURL = url
        sidebar.showCurrent(url)
    }

    // MARK: - 연결

    private func bindPaneArea() {
        paneArea.makeBrowser = { [weak self] tab in
            self?.makeBrowser(for: tab) ?? BrowserViewController(startURL: tab.url)
        }
        paneArea.onSelectTab = { [weak self] tabID in self?.selectTab(tabID) }
        paneArea.onCloseTab = { [weak self] tabID in self?.closeTab(tabID) }
        paneArea.onNewTab = { [weak self] paneID in self?.newTab(inPane: paneID) }
        paneArea.onDropTab = { [weak self] tabID, paneID, index in
            self?.update { $0.dropTab(tabID, onPane: paneID, insertionIndex: index) }
            self?.focusActiveBrowser()
        }
        paneArea.onResizeSplit = { [weak self] splitID, fractions in
            self?.update { $0.setFractions(fractions, forSplit: splitID) }
        }
        paneArea.canAcceptTab = { [weak self] tabID in
            self?.layout.tab(id: tabID) != nil
        }
    }

    private func makeBrowser(for tab: PaneTab) -> BrowserViewController {
        let tabID = tab.id
        let browser = BrowserViewController(startURL: tab.url)
        browser.fileOperations = fileOperations
        browser.searchIndex = searchIndex
        browser.onNavigate = { [weak self] url in self?.tab(tabID, didNavigateTo: url) }
        browser.onOpenInNewTab = { [weak self] url in self?.openInNewTab(url, besideTab: tabID) }
        browser.onOpenInSplit = { [weak self] url in self?.openInSplit(url, besideTab: tabID) }
        browser.onAddToFavorites = { [weak self] url in self?.favorites.add(url) }
        browser.canAddToFavorites = { [weak self] url in self?.favorites.canAdd(url) ?? false }
        browser.volumeProvider = { [weak self] in self?.sidebar.volumeMonitor.volumes ?? [] }
        return browser
    }

    private func bindSidebar() {
        sidebar.onSelect = { [weak self] url in
            self?.activeBrowser?.navigate(to: url)
        }
        sidebar.onSelectTag = { [weak self] tag in
            self?.activeBrowser?.showItems(taggedWith: tag)
        }
        sidebar.onOpenInNewTab = { [weak self] url in
            guard let self else { return }
            self.update { $0.addTab(url: url) }
            self.focusActiveBrowser()
        }
        splitController.onSidebarChange = { [weak self] in
            self?.onStateChange?()
        }
    }

    private func placeWindow(_ window: NSWindow, frame: WindowFrame?) {
        guard let frame else {
            window.center()
            return
        }
        let rect = NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        // 저장한 뒤 화면 배치가 바뀌어 보이지 않는 곳이면 가운데에 띄운다.
        if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
            window.setFrame(rect, display: false)
        } else {
            window.center()
        }
    }

    // MARK: - 탭 동작 (탭 막대·탐색 화면에서)

    func selectTab(_ tabID: UUID) {
        guard let pane = layout.pane(containingTab: tabID) else { return }
        update {
            $0.selectTab(tabID)
            $0.activatePane(pane.id)
        }
        focusActiveBrowser()
    }

    /// 탭을 닫는다. 마지막 칸의 마지막 탭이면 창을 닫는다.
    func closeTab(_ tabID: UUID) {
        if update({ $0.closeTab(tabID) }) == .refusedLastTab {
            window?.performClose(nil)
            return
        }
        focusActiveBrowser()
    }

    /// 칸에 새 탭을 연다. 그 칸의 현재 폴더로 시작한다.
    func newTab(inPane paneID: UUID) {
        guard let pane = layout.pane(id: paneID) else { return }
        update {
            $0.addTab(url: pane.selectedTab.url, toPane: paneID)
            $0.activatePane(paneID)
        }
        focusActiveBrowser()
    }

    private func tab(_ tabID: UUID, didNavigateTo url: URL) {
        guard let current = layout.tab(id: tabID)?.url,
              current.standardizedFileURL.path != url.standardizedFileURL.path else { return }
        update { $0.updateTabURL(tabID, to: url) }
    }

    private func openInNewTab(_ url: URL, besideTab tabID: UUID) {
        guard let pane = layout.pane(containingTab: tabID) else { return }
        update {
            $0.addTab(url: url, toPane: pane.id)
            $0.activatePane(pane.id)
        }
        focusActiveBrowser()
    }

    private func openInSplit(_ url: URL, besideTab tabID: UUID) {
        guard let pane = layout.pane(containingTab: tabID) else { return }
        update { $0.splitPane(pane.id, axis: .sideBySide, url: url) }
        focusActiveBrowser()
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        ViewOptionsCoordinator.shared.activeBrowserDidChange(activeBrowser)
    }

    func windowDidMove(_ notification: Notification) {
        onStateChange?()
    }

    func windowDidResize(_ notification: Notification) {
        onStateChange?()
    }
}
