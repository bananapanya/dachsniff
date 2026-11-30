import AppKit
import FinderPlusCore

/// 앱의 모든 탐색 창을 관리한다: 시작할 때 복원, 새 창, 상태 저장.
///
/// 즐겨찾기 저장소, 볼륨 감시, 파일 작업 창구는 앱에 하나만 두고 모든 창이 같이 쓴다.
/// 상태는 바뀔 때마다 잠시 모았다가 저장하고(갑자기 종료돼도 잃지 않게), 종료할 때 한 번 더 저장한다.
final class WorkspaceCoordinator {
    private let store: PaneLayoutStore?
    private let favorites: FavoritesStore
    private let volumes: VolumeMonitor
    let fileOperations: FileOperationCoordinator
    private let saveDebouncer = Debouncer(delay: 1.0)
    private(set) var controllers: [BrowserWindowController] = []

    /// - Parameter store: nil이면 읽지도 저장하지도 않는다(스냅샷 모드).
    init(store: PaneLayoutStore?, favorites: FavoritesStore, volumes: VolumeMonitor, fileOperations: FileOperationCoordinator) {
        self.store = store
        self.favorites = favorites
        self.volumes = volumes
        self.fileOperations = fileOperations
    }

    private static var homeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    // MARK: - 창 열기

    /// 저장된 상태를 읽어 창들을 띄운다. 없거나 깨졌으면 홈 폴더 창 하나.
    func restoreWindows() {
        let state = WorkspaceState.restored(from: store?.load(), fallbackURL: Self.homeURL)
        open(state)
    }

    /// 주어진 상태의 창들을 띄운다. 맨 앞 창이 마지막에 key 창이 된다.
    func open(_ state: WorkspaceState, bringToFront: Bool = true) {
        let opened = state.windows.map(makeController)
        for controller in opened.reversed() {
            if bringToFront {
                controller.showWindow(nil)
                controller.focusActiveBrowser()
            } else {
                controller.window?.orderBack(nil)
            }
        }
    }

    /// 새 창(⌘N). 홈 폴더로 열고 지금 창에서 조금 비켜 놓는다.
    func openNewWindow() {
        let controller = makeController(WindowState(layout: PaneLayout(url: Self.homeURL)))
        if let window = controller.window, let current = NSApp.keyWindow ?? controllers.first?.window, current !== window {
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: current.frame.minX, y: current.frame.maxY)))
        }
        controller.showWindow(nil)
        controller.focusActiveBrowser()
        scheduleSave()
    }

    private func makeController(_ state: WindowState) -> BrowserWindowController {
        let controller = BrowserWindowController(state: state, favorites: favorites, volumes: volumes, fileOperations: fileOperations)
        controller.onStateChange = { [weak self] in
            self?.scheduleSave()
        }
        controller.onClose = { [weak self] closed in
            // 닫힌 창은 바로 저장 대상에서 뺀다. 컨트롤러는 닫기 처리가 끝날 때까지 살려 둔다.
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
        let sorted = controllers.sorted { lhs, rhs in
            let left = lhs.window.flatMap { window in order.firstIndex { $0 === window } } ?? Int.max
            let right = rhs.window.flatMap { window in order.firstIndex { $0 === window } } ?? Int.max
            return left < right
        }
        return WorkspaceState(windows: sorted.map(\.state))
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
            NSLog("FinderPlus: 창 배치를 저장하지 못했습니다: %@", error.localizedDescription)
        }
    }
}
