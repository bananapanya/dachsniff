import AppKit
import DachsniffCore

/// 앱의 시작과 끝. 앱 전체 명령(열기 요청, 다시 열기, 전역 단축키, 설정, 서버 연결)은 `AppCommandRouter`가 한다.
///
/// Finder 대신 쓰는 앱이라 마지막 창을 닫아도 종료하지 않는다. 종료(⌘Q)할 때는 창 배치(닫은 창 포함)·보기 기억·색인을 저장한다.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: WorkspaceCoordinator?
    private var progressWindow: OperationProgressWindowController?
    private var quitGuard: FileOperationQuitGuard?
    /// 앱에 하나인 퀵서치 색인과 창. 스냅샷 모드에서는 검색 시나리오만 만든다.
    private var searchIndex: SearchIndexService?
    private var quickSearch: QuickSearchWindowController?
    /// 하루 한 번의 폴더 크기 기록과 그 창. 스냅샷 모드에서는 없다.
    private var folderSizeChanges: FolderSizeChangesPresenter?
    /// 열기 요청 처리기를 붙들고 있어야 하므로 시작 전부터 끝까지 산다.
    let router = AppCommandRouter()
    private var fileMenuController: FileMenuController?
    /// 시작이 끝나기 전에 온 열기 요청. 시작이 끝나면 nil(더 모으지 않는다).
    private var launchOpenedURLs: [URL]? = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        // "Finder에서 보기" 이벤트는 앱이 그 요청으로 켜질 때도 받도록 일찍 등록한다. 스냅샷 모드는 시스템과 엮이지 않는다.
        if !DebugSnapshot.isActive { router.installSystemHooks() }
        ExternalLauncher.keepFinderAsViewer()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // DMG·다운로드 폴더에서 바로 실행했으면 응용 프로그램 폴더로 옮기기를 권한다. 옮기거나 다른 사본으로 넘기면 여기서 끝낸다.
        let launchOpenedURLs = self.launchOpenedURLs
        self.launchOpenedURLs = nil
        guard LaunchLocationCheck.run(openedURLs: launchOpenedURLs ?? []) else { return }
        // 탭은 창 안에서 직접 그린다. 시스템 창 탭(보기 메뉴의 "탭 막대 보기" 등)은 끈다.
        NSWindow.allowsAutomaticWindowTabbing = false
        // 스냅샷 모드의 외관은 환경 변수가 정한다(아래 분기).
        if !DebugSnapshot.isActive { ThemeManager.shared.applyAppearance() }
        let menuBuilder = MainMenuBuilder()
        fileMenuController = menuBuilder.fileMenuController
        NSApp.mainMenu = menuBuilder.build()

        let favorites = FavoritesStore(fileURL: AppStorage.fileURL("favorites.json"))
        let volumes = VolumeMonitor()
        // 작업 큐·실행 취소 목록·클립보드는 앱에 하나. 스냅샷 모드는 사용자의 클립보드 대신 따로 이름 붙인 것을 쓴다.
        let fileOperations = FileOperationCoordinator(pasteboard: PasteboardService(pasteboard: DebugSnapshot.pasteboard))

        // 이름이 겹치면 사용자에게 묻는다. 진행률 창은 큐를 스스로 지켜본다.
        fileOperations.conflictPresenter = { conflict, window, reply in
            ConflictDialogPresenter.shared.present(conflict, in: window, completion: reply)
        }

        if let snapshotURL = DebugSnapshot.outputURL {
            DebugSnapshot.applyAppearance()
            if QuickSearchSnapshot.isRequested { QuickSearchSnapshot.run(to: snapshotURL); return }
            if VolumeSearchSnapshot.isRequested { VolumeSearchSnapshot.run(to: snapshotURL); return }
            // 스냅샷 모드: 저장된 작업 공간을 읽지도 쓰지도 않는다. 앱을 앞으로 가져오지 않고 찍은 뒤 종료한다.
            // 색인은 검색 시나리오만, 그 시나리오의 임시 폴더만 한다(사용자의 디스크를 색인하지 않는다).
            // 보기 부품을 따로 찍는 개발용 스냅샷(창 하나에 부품만 띄운다).
            if DebugComponentSnapshot.runIfRequested() { return }
            if ViewModeSnapshot.runIfRequested(output: snapshotURL) { return }
            let coordinator = WorkspaceCoordinator(store: nil, favorites: favorites, volumes: volumes, fileOperations: fileOperations)
            self.coordinator = coordinator
            router.coordinator = coordinator
            if FolderCompareSnapshot.isRequested { FolderCompareSnapshot.run(to: snapshotURL, coordinator: coordinator); return }
            if FolderSizeChangesSnapshot.isRequested { FolderSizeChangesSnapshot.run(to: snapshotURL, coordinator: coordinator); return }
            DebugSystemScenario.router = router
            let scenario = DebugSnapshot.scenario
            if scenario == .search || scenario == .browserTools || scenario == .lean {
                let root = scenario == .search ? DebugSearchScenario.root : DebugViewScenario.root
                let index = SearchIndexService(roots: [root.path])
                setUpQuickSearch(index, coordinator: coordinator)
                if scenario == .browserTools { index.start() }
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
        quitGuard = FileOperationQuitGuard(queue: fileOperations.queue) { NSApp.terminate(nil) }

        let store = PaneLayoutStore(fileURL: AppStorage.fileURL("workspace.json"))
        let coordinator = WorkspaceCoordinator(store: store, favorites: favorites, volumes: volumes, fileOperations: fileOperations)
        self.coordinator = coordinator
        router.coordinator = coordinator
        // 연결된 외장(·설정에 따라 네트워크) 볼륨도 색인한다. 스냅샷 모드는 이 분기에 오지 않는다.
        let index = SearchIndexService(volumes: volumes)
        setUpQuickSearch(index, coordinator: coordinator)
        folderSizeChanges = FolderSizeChangesPresenter(history: FolderSizeHistoryService(index: index), coordinator: coordinator)
        coordinator.restoreWindows()
        router.markReady()
        NSApp.activate(ignoringOtherApps: true)
        // 처음 실행이면 탐색 창 위에 "Finder 대신 쓰기" 안내 창을 한 번 띄운다.
        router.showSetupAssistantOnFirstLaunch()
        router.updates.isBusy = { [weak fileOperations] in fileOperations?.queue.hasUnfinishedOperations == true }
        router.updates.start()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let quitGuard, quitGuard.needsConfirmation else { return .terminateNow }
        // 다시 ⌘Q를 눌러 예약을 취소할 수도 있다. 응답 중에는 자동 종료하지 않는다.
        quitGuard.choose(.keepWorking)
        let alert = NSAlert()
        alert.messageText = "아직 끝나지 않은 파일 작업이 있습니다."
        alert.informativeText = "‘작업 완료 후 종료’를 선택하면 일시 정지한 작업도 재개합니다.\n‘작업 취소 후 종료’를 선택하면 완료된 항목은 유지하고 임시 파일을 삭제합니다."
        alert.addButton(withTitle: "계속 사용")
        alert.addButton(withTitle: "작업 완료 후 종료")
        alert.addButton(withTitle: "작업 취소 후 종료").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertSecondButtonReturn: quitGuard.choose(.finishThenQuit)
        case .alertThirdButtonReturn: quitGuard.choose(.cancelThenQuit)
        default: return .terminateCancel
        }
        // 대기 중에도 충돌 질문에 답하고 작업 창을 조작할 수 있게 종료를 다시 요청한다.
        progressWindow?.showWindow()
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 정보 창과 태그 패널은 닫힐 때 입력하던 설명과 태그를 저장한다.
        TagEditorPresenter.shared.close()
        InfoWindowPresenter.shared.closeAll()
        coordinator?.saveNow()
        router.uninstallSystemHooks()
        FolderViewSettings.shared.flush()
        TrashCatalog.flush(timeout: 2)
        PendingMetadataWrites.wait(timeout: 2)
        // 받아 둔 새 버전을 설치한다(앱 번들을 바꿔 놓는 것뿐이라 바로 끝난다). 스냅샷 모드에서는 받은 것이 없어 아무 일도 하지 않는다.
        router.updates.installBeforeQuit()
        guard let searchIndex, searchIndex.isRunning else { return }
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
        router.quickSearch = quickSearch
        router.searchIndex = index
        // 앱에서 꺼낼 때 색인이 먼저 그 볼륨을 놓게 한다.
        VolumeEjectCommand.searchIndex = index
    }

    // MARK: - Finder 대신 쓰기

    /// 마지막 창을 닫아도 종료하지 않는다(Finder처럼 늘 떠 있다).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Dock 아이콘을 눌렀을 때. 탐색 창이 없으면 마지막으로 닫은 창을 다시 연다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        router.reopen()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        router.applicationDidBecomeActive()
        router.updates.applicationDidBecomeActive()
    }

    /// 업데이트가 준비되면 Dock의 ↑를 보고 바로 설치 창을 열 수 있게 한다. 왼쪽 클릭은 그대로 탐색 창을 연다.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "새 윈도우", action: #selector(newWindowFromDock(_:)), keyEquivalent: "").target = self
        if case .ready = router.updates.state {
            menu.addItem(withTitle: router.updates.menuTitle, action: #selector(checkForUpdates(_:)), keyEquivalent: "").target = self
        }
        return menu
    }

    /// Dock 메뉴는 앱을 앞으로 가져오지 않는다.
    @objc private func newWindowFromDock(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        newWindow(sender)
    }

    /// 폴더 열기(Dock 아이콘에 놓기, `open -a Dachsniff 폴더`, 기본 앱으로 지정한 뒤 다른 앱의 폴더 열기).
    func application(_ application: NSApplication, open urls: [URL]) {
        // 시작과 함께 온 요청은 설치 위치 확인이 다른 사본으로 넘길 수 있게 따로 모아 둔다.
        launchOpenedURLs?.append(contentsOf: urls)
        router.openRequests.handle(openingURLs: urls)
    }

    // MARK: - 메뉴 액션

    /// 새 윈도우(⌘N). 창이 하나도 없을 때도 받을 수 있게 앱 delegate에 둔다.
    @objc func newWindow(_ sender: Any?) {
        coordinator?.openNewWindow()
    }

    // 다음 세 명령은 탐색 창이 앞에 있으면 그 창이 받는다. 설정·정보 창이 앞에 있거나 창이 없을 때만 여기로 온다.

    /// 새 탭(⌘T). 맨 앞 탐색 창에 열고, 탐색 창이 없으면 새 창을 연다.
    @objc func newBrowserTab(_ sender: Any?) {
        guard let coordinator, let controller = coordinator.frontmostController else { return newWindow(sender) }
        controller.newBrowserTab(sender)
        coordinator.bringToFront(controller)
    }

    /// 탭 닫기(⌘W). 앞에 있는 창을 닫는다.
    @objc func closeBrowserTab(_ sender: Any?) {
        NSApp.keyWindow?.performClose(sender)
    }

    /// 닫은 탭 다시 열기(⇧⌘T). 탐색 창이 하나도 없으면 마지막으로 닫은 창을 다시 연다.
    @objc func reopenClosedTab(_ sender: Any?) {
        router.reopen()
    }

    /// 작업 진행 상황 창을 연다.
    @objc func showOperationProgress(_ sender: Any?) {
        progressWindow?.showWindow()
    }

    /// 용량 변화 창을 연다.
    @objc func showFolderSizeChanges(_ sender: Any?) {
        folderSizeChanges?.show()
    }

    /// 퀵서치 창을 띄우거나 닫는다.
    @objc func toggleQuickSearch(_ sender: Any?) {
        quickSearch?.toggle()
    }

    /// 설정 창(⌘,).
    @objc func showSettings(_ sender: Any?) {
        router.showSettings()
    }

    @objc func showSearchSettings(_ sender: Any?) {
        router.settingsController.showSearch()
    }

    @objc func showAbout(_ sender: Any?) {
        AboutPanel.show()
    }

    /// 업데이트 확인. 결과를 알림으로 보인다.
    @objc func checkForUpdates(_ sender: Any?) {
        router.updates.checkNow()
    }

    @objc func showUpdateStatus(_ sender: Any?) {
        router.updates.showStatus()
    }

    /// 서버에 연결(⌘K). 창이 없어도 동작한다.
    @objc func connectToServer(_ sender: Any?) {
        router.connectToServer(address: sender as? String)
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
        case #selector(newBrowserTab(_:)):
            // 대화상자가 붙어 있는 창에는 그 뒤로 탭이 열린다.
            return coordinator?.frontmostController?.window?.attachedSheet == nil
        case #selector(closeBrowserTab(_:)):
            return NSApp.keyWindow.map { $0.attachedSheet == nil && $0.styleMask.contains(.closable) } ?? false
        case #selector(reopenClosedTab(_:)):
            return coordinator?.controllers.isEmpty ?? false
        case #selector(checkForUpdates(_:)):
            menuItem.title = router.updates.menuTitle
            return true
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
