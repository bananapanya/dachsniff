import AppKit
import FinderPlusCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: WorkspaceCoordinator?
    private var progressWindow: OperationProgressWindowController?
    /// 앱에 하나인 퀵서치 색인과 창. 스냅샷 모드에서는 검색 시나리오만 만든다.
    private var searchIndex: SearchIndexService?
    private var quickSearch: QuickSearchWindowController?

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
            if QuickSearchSnapshot.isRequested { QuickSearchSnapshot.run(to: snapshotURL); return }
            // 스냅샷 모드: 저장된 작업 공간을 읽지도 쓰지도 않는다. 앱을 앞으로 가져오지 않고 찍은 뒤 종료한다.
            // 색인은 검색 시나리오만, 그 시나리오의 임시 폴더만 한다(사용자의 디스크를 색인하지 않는다).
            NSApp.appearance = DebugSnapshot.appearance
            // 보기 부품을 따로 찍는 개발용 스냅샷(창 하나에 부품만 띄운다).
            if DebugComponentSnapshot.runIfRequested() { return }
            if ViewModeSnapshot.runIfRequested(output: snapshotURL) { return }
            let coordinator = WorkspaceCoordinator(store: nil, favorites: favorites, volumes: volumes, fileOperations: fileOperations)
            self.coordinator = coordinator
            let scenario = DebugSnapshot.scenario
            if scenario == .search {
                let index = SearchIndexService(roots: [DebugSearchScenario.root.path])
                setUpQuickSearch(index, coordinator: coordinator)
                DebugSearchScenario.quickSearch = quickSearch
            }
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
        setUpQuickSearch(SearchIndexService(), coordinator: coordinator)
        coordinator.restoreWindows()
        NSApp.activate(ignoringOtherApps: true)
        // 창이 뜬 뒤 백그라운드에서 색인한다(스냅샷이 있으면 읽고 변경분만 재생).
        searchIndex?.start(after: 2)
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.saveNow()
        FolderViewSettings.shared.flush()
        guard let searchIndex else { return }
        // 색인 저장은 디스크 크기에 따라 잠깐 걸린다. 창을 먼저 내려 종료가 바로 된 것처럼 보이게 한 뒤 기다린다.
        for window in NSApp.windows where window.isVisible {
            window.orderOut(nil)
        }
        searchIndex.stop()
    }

    /// 퀵서치 색인과 창을 만들고, 창에서 고른 항목을 탐색 창에 열게 잇는다. 색인 시작은 부르는 쪽이 정한다.
    private func setUpQuickSearch(_ index: SearchIndexService, coordinator: WorkspaceCoordinator) {
        searchIndex = index
        coordinator.searchIndex = index
        let quickSearch = QuickSearchWindowController(service: index)
        quickSearch.onReveal = { [weak coordinator] url in coordinator?.reveal(url) }
        quickSearch.onOpenFolder = { [weak coordinator] url in coordinator?.openFolder(url) }
        self.quickSearch = quickSearch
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

    /// 퀵서치 창을 띄우거나 닫는다.
    @objc func toggleQuickSearch(_ sender: Any?) {
        quickSearch?.toggle()
    }

    /// 퀵서치 색인을 처음부터 다시 만든다. 진행 상황은 퀵서치 창의 상태 줄에만 보이므로 창을 띄운다.
    @objc func rebuildSearchIndex(_ sender: Any?) {
        searchIndex?.rebuild()
        quickSearch?.show()
    }
}

// MARK: - NSMenuItemValidation

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleQuickSearch(_:)):
            return quickSearch != nil
        case #selector(rebuildSearchIndex(_:)):
            guard let status = searchIndex?.status else { return false }
            // 이미 처음부터 색인하는 중이면 다시 시작하지 않는다.
            if case .building = status.state { return false }
            return true
        default:
            return true
        }
    }
}
