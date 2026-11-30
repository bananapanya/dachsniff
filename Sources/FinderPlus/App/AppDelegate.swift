import AppKit
import FinderPlusCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: WorkspaceCoordinator?
    private var progressWindow: OperationProgressWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 탭은 창 안에서 직접 그린다. 시스템 창 탭(보기 메뉴의 "탭 막대 보기" 등)은 끈다.
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenuBuilder().build()

        let favorites = FavoritesStore(fileURL: AppStorage.fileURL("favorites.json"))
        let volumes = VolumeMonitor()
        // 작업 큐·실행 취소 목록·클립보드는 앱에 하나. 스냅샷 모드는 사용자의 클립보드 대신 따로 이름 붙인 것을 쓴다.
        let fileOperations = FileOperationCoordinator(pasteboard: PasteboardService(pasteboard: DebugSnapshot.pasteboard))

        // 이름이 겹치면 사용자에게 묻는다. 진행률 창은 큐를 스스로 지켜본다.
        fileOperations.conflictPresenter = { conflict, window, reply in
            ConflictDialogPresenter.shared.present(conflict, in: window, completion: reply)
        }

        if let snapshotURL = DebugSnapshot.outputURL {
            // 스냅샷 모드: 저장된 작업 공간을 읽지도 쓰지도 않는다. 앱을 앞으로 가져오지 않고 찍은 뒤 종료한다.
            NSApp.appearance = DebugSnapshot.appearance
            let coordinator = WorkspaceCoordinator(store: nil, favorites: favorites, volumes: volumes, fileOperations: fileOperations)
            self.coordinator = coordinator
            let scenario = DebugSnapshot.scenario
            let start = DebugSnapshot.startURL ?? FileManager.default.homeDirectoryForCurrentUser
            coordinator.open(scenario.workspace(start: start), bringToFront: false)
            guard let controller = coordinator.controllers.first else { exit(1) }
            scenario.perform(on: controller) {
                DebugSnapshot.schedule(for: controller, to: snapshotURL)
            }
            return
        }

        progressWindow = OperationProgressWindowController(queue: fileOperations.queue)

        let store = PaneLayoutStore(fileURL: AppStorage.fileURL("workspace.json"))
        let coordinator = WorkspaceCoordinator(store: store, favorites: favorites, volumes: volumes, fileOperations: fileOperations)
        self.coordinator = coordinator
        coordinator.restoreWindows()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.saveNow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: - 메뉴 액션

    /// 새 윈도우(⌘N). 창이 하나도 없을 때도 받을 수 있게 앱 delegate에 둔다.
    @objc func newWindow(_ sender: Any?) {
        coordinator?.openNewWindow()
    }

    /// 작업 진행 상황 창을 연다.
    @objc func showOperationProgress(_ sender: Any?) {
        progressWindow?.showWindow()
    }
}
