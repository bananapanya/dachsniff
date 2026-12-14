import AppKit
import DachsniffCore

/// 앱 전체의 명령을 받아 맞는 곳으로 보낸다(7단계: Finder 대신 쓰기). `AppDelegate`는 이것에 넘기기만 한다.
///
/// - 다른 앱의 "폴더 열기"(Dock 아이콘에 폴더 놓기, `open -a Dachsniff 폴더`, 기본 앱으로 지정한 뒤의 폴더 열기)와
///   "Finder에서 보기": 맨 앞 창의 활성 칸에 새 탭으로 연다(`WorkspaceCoordinator.handle`). 창이 준비되기 전에 온 요청은
///   모아 두었다가 `markReady()` 뒤에 처리한다(앱이 이 요청으로 막 켜진 경우).
/// - 다시 열기: 탐색 창이 없을 때 Dock 아이콘을 누르거나, 앱이 활성화되거나, 전역 단축키를 누르면 마지막으로 닫은 창을 연다.
/// - 전역 단축키(설정의 단축키 탭): "Dachsniff 불러오기", "퀵서치". 기본값은 없고 사용자가 정해야 등록된다.
/// - 설정 창(⌘,), "Finder 대신 쓰기" 안내 창(처음 실행 때 한 번, 설정 > 일반에서 다시), 서버에 연결(⌘K).
///
/// 스냅샷 모드에서는 Apple 이벤트 처리기와 전역 단축키를 등록하지 않는다(`installSystemHooks`를 부르지 않는다).
final class AppCommandRouter {
    /// `AppDelegate`가 계속 들고 있어야 한다(Apple 이벤트 관리자는 처리기를 붙잡지 않는다).
    let openRequests = OpenRequestHandler()
    let updates = UpdateService()
    let hotKeys = HotKeyController(store: HotKeySettingsStore(defaults: AppStorage.defaults))

    var coordinator: WorkspaceCoordinator? {
        didSet { coordinator?.updateBadge = updates.state.badge }
    }
    var quickSearch: QuickSearchWindowController?
    var searchIndex: SearchIndexService?

    private var pending: [OpenRequest] = []
    private var isReady = false
    private var settingsWindow: SettingsWindowController?
    private var setupWindow: SetupAssistantWindowController?
    private var serverPanel: ConnectToServerPanelController?

    init() {
        updates.onBadgeChange = { [weak self] in self?.coordinator?.updateBadge = $0 }
        openRequests.onRequest = { [weak self] request in self?.route(request) }
        hotKeys.setHandler(.bringToFront) { [weak self] in self?.bringToFront() }
        hotKeys.setHandler(.quickSearch) { [weak self] in self?.quickSearch?.toggle() }
    }

    /// "Finder에서 보기" Apple 이벤트 처리기와 저장된 전역 단축키를 등록한다. 일반 실행에서만 부른다.
    func installSystemHooks() {
        openRequests.install()
        for (action, error) in hotKeys.applyStoredCombinations() {
            NSLog("Dachsniff: 전역 단축키(%@)를 등록하지 못했습니다: %@", action.title, error.localizedDescription)
        }
    }

    func uninstallSystemHooks() {
        hotKeys.unregisterAll()
        openRequests.uninstall()
    }

    // MARK: - 열기 요청

    /// 창이 준비됐다. 기다리던 요청을 처리한다.
    func markReady() {
        isReady = true
        let waiting = pending
        pending = []
        waiting.forEach(route)
    }

    func route(_ request: OpenRequest) {
        guard isReady, let coordinator else {
            pending.append(request)
            return
        }
        coordinator.handle(request)
        if !DebugSnapshot.isActive { NSApp.activate(ignoringOtherApps: true) }
    }

    // MARK: - 다시 열기

    /// Dock 아이콘(`applicationShouldHandleReopen`): 탐색 창이 없으면 다시 연다.
    func reopen() {
        coordinator?.reopenWindow()
    }

    /// 앱이 활성화됐는데 보이는 창이 하나도 없으면 탐색 창을 다시 연다. 퀵서치·설정·정보 창이 떠 있으면 그대로 둔다.
    func applicationDidBecomeActive() {
        searchIndex?.refreshFullDiskAccess()
        let hasVisibleWindow = NSApp.windows.contains { $0.isVisible && ($0.styleMask.contains(.titled) || $0 is NSPanel) }
        guard isReady, let coordinator, coordinator.controllers.isEmpty, !hasVisibleWindow else { return }
        coordinator.reopenWindow()
    }

    /// 전역 단축키 "Dachsniff 불러오기": 앞으로 가져오고, 창이 없으면 연다.
    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        coordinator?.reopenWindow()
    }

    // MARK: - 설정, 서버

    /// 설정 창(⌘,). 처음 열 때 실제 연결로 만든다. 상태를 읽기만 하고, 바꾸는 것은 사용자가 누른 단추뿐이다.
    func showSettings() {
        settingsController.show()
    }

    var settingsController: SettingsWindowController {
        if let settingsWindow { return settingsWindow }
        let controller = SettingsWindowController(environment: settingsEnvironment())
        settingsWindow = controller
        return controller
    }

    func settingsEnvironment() -> SettingsEnvironment {
        SettingsEnvironment(
            terminal: DefaultsTerminalSettings(),
            launchAtLogin: LaunchAtLoginService(),
            defaultViewer: DefaultFileViewerService(),
            hotKeys: hotKeys,
            search: searchSettings,
            updates: updates,
            showSetupAssistant: { [weak self] in self?.showSetupAssistant() })
    }

    /// "Finder 대신 쓰기" 안내 창. 상태를 읽기만 하고, 바꾸는 것은 사용자가 누른 단추뿐이다.
    func showSetupAssistant() {
        setupController.show()
        NSApp.activate(ignoringOtherApps: true)
    }

    var setupController: SetupAssistantWindowController {
        if let setupWindow { return setupWindow }
        let controller = SetupAssistantWindowController(environment: settingsEnvironment())
        setupWindow = controller
        return controller
    }

    /// 처음 실행이면 안내 창을 한 번 띄운다. 이미 띄운 적이 있으면 아무것도 하지 않는다.
    func showSetupAssistantOnFirstLaunch(defaults: UserDefaults = AppStorage.defaults) {
        guard !defaults.bool(forKey: SetupAssistantWindowController.shownKey) else { return }
        defaults.set(true, forKey: SetupAssistantWindowController.shownKey)
        showSetupAssistant()
    }

    private var searchSettings: SearchSettingsControlling {
        if let searchIndex { return SearchSettingsBinding(index: searchIndex) }
        // 색인이 없는 실행(일부 스냅샷)에서도 창이 뜨게 한다.
        return SearchSettingsBinding(index: SearchIndexService())
    }

    /// 서버에 연결(⌘K). 볼륨이 마운트되면 맨 앞 창의 활성 칸이 그 볼륨으로 간다.
    func connectToServer(address: String? = nil) {
        // 메뉴 액션은 메인 스레드에서 온다.
        MainActor.assumeIsolated {
            let panel = serverPanel ?? ConnectToServerPanelController(
                recents: RecentServersStore(fileURL: AppStorage.fileURL("recent-servers.json")))
            panel.onMounted = { [weak self] url in self?.coordinator?.showMountedVolume(url) }
            serverPanel = panel
            let parent = NSApp.keyWindow?.windowController is BrowserWindowController ? NSApp.keyWindow : nil
            panel.show(attachedTo: parent, address: address)
        }
    }
}
