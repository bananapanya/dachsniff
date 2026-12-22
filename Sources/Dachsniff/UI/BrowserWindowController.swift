import AppKit
import DachsniffCore

/// 탐색 창 하나. 이 창의 `PaneLayout`을 갖고 있는 유일한 곳이다.
///
/// 흐름: 사용자 동작 → `update`로 모델을 바꿈 → `PaneAreaViewController.render`가 뷰를 모델에 맞춤.
/// 메뉴 명령은 `BrowserWindowController+Commands.swift`, 활성 칸 추적은 `+Focus.swift`,
/// 탭·사이드바에 파일을 놓는 처리는 `+FileDrop.swift`, 탐색 화면 만들기·연결은 `+Browsers.swift`,
/// 탭 끌어 놓기(분할, 다른 창으로 옮기기, 새 창으로 떼어 내기)와 탭 문맥 메뉴는 `+TabTransfer.swift`·`+TabMenu.swift`에 있다.
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    private static let defaultContentSize = NSSize(width: 1100, height: 680)

    /// 저장할 상태(레이아웃, 사이드바, 창 위치)가 바뀌었을 때.
    var onStateChange: (() -> Void)?
    /// 창이 닫힐 때.
    var onClose: ((BrowserWindowController) -> Void)?
    /// 폴더 비교 창을 열 때. 정해지지 않은 쪽은 nil이다.
    var onCompareFolders: ((BothSides<URL?>) -> Void)?
    /// 다른 창과 탭을 주고받는 곳(모든 창을 아는 `WorkspaceCoordinator`).
    weak var tabTransfer: TabTransferRouting?
    /// 마지막 탭을 다른 창으로 옮겨 곧 닫히는 창. 레이아웃에는 그 탭이 남아 있으므로 다시 그리지 않고,
    /// "마지막으로 닫은 창"으로도 기억하지 않는다.
    var isEmptiedByTransfer = false

    var closedTabs = ClosedTabs()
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
    /// 전체 화면이 되기 전의 위치와 크기. 전체 화면에서 종료해도 다음에 원래 크기로 열리게 이것을 저장한다.
    private var frameBeforeFullScreen: NSRect?
    /// 창 제목(폴더 표시 이름)이 늦게 읽히면 다시 맞춘다.
    private var titleObservation: Observation?

    init(
        state: WindowState,
        favorites: FavoritesStore,
        volumes: VolumeMonitor,
        fileOperations: FileOperationCoordinator,
        searchIndex: SearchIndexService? = nil,
        transferredBrowsers: [UUID: BrowserViewController] = [:]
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
        // 다른 창에서 떼어 온 탭은 탐색 화면을 그대로 이어 쓴다(이력·선택·스크롤 위치).
        for (tabID, browser) in transferredBrowsers {
            adoptBrowser(browser, forTab: tabID)
        }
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
            frame: (frameBeforeFullScreen ?? window?.frame).map(WindowFrame.init)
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
        guard !isEmptiedByTransfer else { return }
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
            self?.dropTab(tabID, on: .tabBar(paneID: paneID, index: index))
        }
        paneArea.canDropTabOnContent = { [weak self] tabID, paneID, zone in
            self?.canDropTab(tabID, on: .content(paneID: paneID, zone: zone)) ?? false
        }
        paneArea.onDropTabOnContent = { [weak self] tabID, paneID, zone in
            self?.dropTab(tabID, on: .content(paneID: paneID, zone: zone)) ?? false
        }
        paneArea.menuForTab = { [weak self] tabID in self?.tabContextMenu(for: tabID) }
        paneArea.onResizeSplit = { [weak self] splitID, fractions in
            self?.update { $0.setFractions(fractions, forSplit: splitID) }
        }
        paneArea.canAcceptTab = { [weak self] tabID in
            self?.canAcceptTab(tabID) ?? false
        }
    }

    private func bindSidebar() {
        sidebar.onShortcut = { [weak self] in self?.activeBrowser?.openShortcut($0) }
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
        let before = layout
        if update({ $0.closeTab(tabID) }) == .refusedLastTab {
            window?.performClose(nil)
            return
        }
        closedTabs.remember(tabID, in: before)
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

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        ViewOptionsCoordinator.shared.activeBrowserDidChange(activeBrowser)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        frameBeforeFullScreen = window?.frame
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        frameBeforeFullScreen = nil
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        frameBeforeFullScreen = nil
        onStateChange?()
    }

    func windowDidMove(_ notification: Notification) {
        onStateChange?()
    }

    func windowDidResize(_ notification: Notification) {
        onStateChange?()
    }
}
