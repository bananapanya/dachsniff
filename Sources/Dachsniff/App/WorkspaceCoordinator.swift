import AppKit
import DachsniffCore

/// 앱의 모든 탐색 창을 관리한다: 시작할 때 복원, 새 창, 상태 저장, 마지막 창을 닫은 뒤 다시 열기.
///
/// 즐겨찾기 저장소, 볼륨 감시, 파일 작업 창구, 퀵서치 색인은 앱에 하나만 두고 모든 창이 같이 쓴다.
/// 상태는 바뀔 때마다 잠시 모았다가 저장하고(갑자기 종료돼도 잃지 않게), 종료할 때 한 번 더 저장한다.
/// 마지막으로 닫은 창(`lastClosedWindow`)도 함께 저장해, 창이 없을 때 다시 열거나 다음에 실행할 때 그 창을 되살린다.
/// 다른 앱의 열기 요청과 꺼낸 볼륨 처리는 `+Requests.swift`, 창 사이 탭 옮기기와 새 창으로 떼어 내기는 `+TabTransfer.swift`,
/// 폴더 비교 창은 `+FolderCompare.swift`에 있다.
final class WorkspaceCoordinator {
    private let store: PaneLayoutStore?
    private let favorites: FavoritesStore
    private let volumes: VolumeMonitor
    let fileOperations: FileOperationCoordinator
    private let saveDebouncer = Debouncer(delay: 1.0)
    private(set) var controllers: [BrowserWindowController] = []
    /// 열려 있는 폴더 비교 창(`+FolderCompare.swift`).
    var compareWindows: [FolderCompareWindowController] = []
    var updateBadge: UpdateBadge? {
        didSet { for controller in controllers { controller.paneArea.updateBadge = updateBadge } }
    }
    /// 마지막으로 닫은 창의 상태. 창이 모두 닫힌 뒤 다시 열 때 쓴다.
    private(set) var lastClosedWindow: WindowState?
    var volumeObservations: [NotificationObservation] = []
    /// 앱 전체의 퀵서치 색인. 창을 열기 전에 넣는다(그 뒤에 연 창의 탐색 화면부터 쓴다). 스냅샷 모드에서는 보통 nil.
    var searchIndex: SearchIndexService?

    /// - Parameter store: nil이면 읽지도 저장하지도 않는다(스냅샷 모드).
    init(store: PaneLayoutStore?, favorites: FavoritesStore, volumes: VolumeMonitor, fileOperations: FileOperationCoordinator) {
        self.store = store
        self.favorites = favorites
        self.volumes = volumes
        self.fileOperations = fileOperations
        observeVolumes()
        TabDragSession.handler = self
    }

    private static var homeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    // MARK: - 창 열기

    /// 저장된 상태를 읽어 창들을 띄운다. 없거나 깨졌으면 홈 폴더 창 하나.
    func restoreWindows() {
        let loaded = store?.load()
        lastClosedWindow = loaded?.lastClosedWindow
        let state = WorkspaceState.restored(from: loaded, fallbackURL: Self.homeURL)
        open(state)
    }

    /// 탐색 창이 하나도 없으면 마지막으로 닫은 창(없으면 홈)을 다시 연다. 있으면 맨 앞 창을 앞으로 가져온다.
    /// Dock 아이콘 누르기, 창 없이 앱이 활성화될 때, 전역 단축키 "Dachsniff 불러오기"가 부른다.
    func reopenWindow() {
        if let controller = frontmostController {
            bringToFront(controller)
            return
        }
        let window = WorkspaceState(lastClosedWindow: lastClosedWindow).reopenedWindow(fallbackURL: Self.homeURL)
        let controller = makeController(window)
        controller.showWindow(nil)
        controller.focusActiveBrowser()
        scheduleSave()
    }

    /// 주어진 상태의 창들을 띄운다. 맨 앞 창이 마지막에 key 창이 된다.
    func open(_ state: WorkspaceState, bringToFront: Bool = true) {
        let opened = state.windows.map { makeController($0) }
        for controller in opened.reversed() {
            if bringToFront {
                controller.showWindow(nil)
                controller.focusActiveBrowser()
            } else {
                controller.window?.orderBack(nil)
            }
        }
    }

    /// 새 창(⌘N). 홈 폴더(또는 `url`)로 연다. 크기와 사이드바는 맨 앞 탐색 창을 따르고, 조금 비켜 놓는다.
    @discardableResult
    func openNewWindow(at url: URL? = nil) -> BrowserWindowController {
        let front = frontmostController
        var state = front?.state ?? WindowState(layout: PaneLayout(url: Self.homeURL))
        state.layout = PaneLayout(url: url ?? Self.homeURL)
        let controller = makeController(state)
        if let window = controller.window, let frame = state.frame, let screen = front?.window?.screen ?? .main {
            Self.cascade(window, from: frame, in: screen.visibleFrame)
        }
        controller.showWindow(nil)
        controller.focusActiveBrowser()
        scheduleSave()
        return controller
    }

    /// `window`를 `frame`에서 조금 비켜 놓는다. 화면을 가득 채운 창에서 열어도 보이는 영역 밖으로 나가지 않는다.
    static func cascade(_ window: NSWindow, from frame: WindowFrame, in visible: NSRect) {
        let corner = window.cascadeTopLeft(from: NSPoint(x: frame.x, y: frame.y + frame.height))
        let size = window.frame.size
        let placed = TearOffPlacement.frame(
            width: size.width, height: size.height, cursorX: corner.x, cursorY: corner.y, anchorX: 0, anchorY: size.height,
            visible: WindowFrame(visible)
        )
        window.setFrameOrigin(NSPoint(x: placed.x, y: placed.y))
    }

    // MARK: - 퀵서치에서 열기

    /// 맨 앞 탐색 창의 활성 칸에서 항목의 상위 폴더를 열고 항목을 선택한다. 창이 없으면 그 폴더로 새 창을 연다.
    func reveal(_ url: URL) {
        guard let controller = frontmostController else {
            openNewWindow(at: url.deletingLastPathComponent()).activeBrowser?.reveal([url])
            return
        }
        controller.activeBrowser?.reveal([url])
        bringToFront(controller)
    }

    /// 맨 앞 탐색 창의 활성 칸에서 폴더를 연다. 창이 없으면 그 폴더로 새 창을 연다.
    func openFolder(_ url: URL) {
        guard let controller = frontmostController else {
            openNewWindow(at: url)
            return
        }
        controller.activeBrowser?.navigate(to: url)
        bringToFront(controller)
    }

    /// 화면 앞뒤 순서로 가장 앞에 있는 탐색 창. 모두 최소화돼 있으면 첫 창.
    var frontmostController: BrowserWindowController? {
        for window in NSApp.orderedWindows {
            if let controller = controllers.first(where: { $0.window === window }) { return controller }
        }
        return controllers.first
    }

    func bringToFront(_ controller: BrowserWindowController) {
        if controller.window?.isMiniaturized == true { controller.window?.deminiaturize(nil) }
        controller.showWindow(nil)
        controller.focusActiveBrowser()
    }

    /// 창 컨트롤러를 만들어 목록에 넣는다(아직 띄우지 않는다).
    /// `browsers`는 다른 창에서 떼어 온 탭의 탐색 화면(탭 id별)이다.
    func makeController(_ state: WindowState, browsers: [UUID: BrowserViewController] = [:]) -> BrowserWindowController {
        let controller = BrowserWindowController(
            state: state, favorites: favorites, volumes: volumes, fileOperations: fileOperations, searchIndex: searchIndex,
            transferredBrowsers: browsers
        )
        controller.tabTransfer = self
        controller.onCompareFolders = { [weak self] in _ = self?.compareFolders($0) }
        controller.paneArea.updateBadge = updateBadge
        controller.onStateChange = { [weak self] in
            self?.scheduleSave()
        }
        controller.onClose = { [weak self] closed in
            // 닫힌 창은 바로 저장 대상에서 뺀다. 컨트롤러는 닫기 처리가 끝날 때까지 살려 둔다.
            // 마지막 탭을 다른 창으로 옮겨 닫히는 창은 다시 열 창으로 기억하지 않는다(그 탭은 다른 창에 있다).
            if !closed.isEmptiedByTransfer { self?.lastClosedWindow = closed.state }
            self?.controllers.removeAll { $0 === closed }
            DispatchQueue.main.async { withExtendedLifetime(closed) {} }
            self?.scheduleSave()
        }
        controllers.append(controller)
        return controller
    }

    // MARK: - 저장

    /// 앞에서 뒤 순서의 창 상태.
    var currentState: WorkspaceState {
        let order = NSApp.orderedWindows
        // 마지막 탭을 내주고 닫히는 중인 창은 뺀다(그 탭은 이미 다른 창에 있다).
        let sorted = controllers.filter { !$0.isEmptiedByTransfer }.sorted { lhs, rhs in
            let left = lhs.window.flatMap { window in order.firstIndex { $0 === window } } ?? Int.max
            let right = rhs.window.flatMap { window in order.firstIndex { $0 === window } } ?? Int.max
            return left < right
        }
        return WorkspaceState(windows: sorted.map(\.state), lastClosedWindow: lastClosedWindow)
    }

    func scheduleSave() {
        guard store != nil else { return }
        saveDebouncer.schedule { [weak self] in
            self?.saveNow()
        }
    }

    /// 지금 저장한다(종료할 때).
    func saveNow() {
        saveDebouncer.cancel()
        guard let store else { return }
        do {
            try store.save(currentState)
        } catch {
            NSLog("Dachsniff: 창 배치를 저장하지 못했습니다: %@", error.localizedDescription)
        }
    }
}
