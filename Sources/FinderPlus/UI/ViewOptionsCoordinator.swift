import AppKit
import FinderPlusCore

/// 앱에 하나인 보기 옵션 패널(⌘J)을 활성 탐색 화면의 폴더 설정에 묶는다.
///
/// - 패널이 떠 있는 동안 활성 칸·창이 바뀌거나, 그 칸이 다른 폴더로 가거나 설정이 바뀌면 패널 내용을 맞춘다.
/// - 패널에서 바꾼 값은 그 탐색 화면의 `changeViewSettings`로 간다(그 폴더에 기억한다).
/// - "기본값으로 사용"은 전역 기본으로, "이 폴더 초기화"는 그 폴더의 기억을 지운다(다른 탭도 알림으로 맞춘다).
final class ViewOptionsCoordinator {
    static let shared = ViewOptionsCoordinator()

    private lazy var panel: ViewOptionsPanelController = {
        let panel = ViewOptionsPanelController()
        // 스냅샷 모드는 앱을 앞으로 가져오지 않으므로 패널이 숨지 않게 한다.
        if DebugSnapshot.isActive { panel.window?.hidesOnDeactivate = false }
        panel.onChange = { [weak self] settings in
            self?.target?.changeViewSettings { $0 = settings }
        }
        panel.onUseAsDefaults = { [weak self] settings in
            guard let target = self?.target else { return }
            target.folderSettings.useAsDefault(settings)
        }
        panel.onResetFolder = { [weak self] in
            guard let target = self?.target else { return }
            target.folderSettings.reset(target.settingsFolder)
            target.storedViewSettingsDidChange()
        }
        return panel
    }()
    private var panelCreated = false
    private weak var target: BrowserViewController?

    var isShown: Bool { panelCreated && panel.isShown }

    /// ⌘J: 이 탐색 화면을 대상으로 띄우거나 닫는다.
    func toggle(for browser: BrowserViewController) {
        panelCreated = true
        target = browser
        panel.toggle(for: browser.settingsFolder, settings: browser.viewSettings)
    }

    /// 활성 탐색 화면이 바뀌었을 때(칸·탭·창). 패널이 떠 있으면 대상을 바꾼다.
    func activeBrowserDidChange(_ browser: BrowserViewController?) {
        guard isShown, let browser, browser !== target else { return }
        target = browser
        panel.show(for: browser.settingsFolder, settings: browser.viewSettings)
    }

    /// 탐색 화면의 설정이나 폴더가 바뀌었을 때. 그 화면이 대상이고 패널이 떠 있으면 맞춘다.
    func settingsDidChange(in browser: BrowserViewController) {
        guard isShown, browser === target else { return }
        panel.show(for: browser.settingsFolder, settings: browser.viewSettings)
    }

    /// 스냅샷 시나리오용: 패널(단추를 누른 것과 같은 콜백을 부르고, 창을 찍는다).
    var panelForTesting: ViewOptionsPanelController? { panelCreated ? panel : nil }
}
