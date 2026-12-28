import AppKit

/// 설정 창(⌘,). 일반 · 모양 · 단축키 · 검색 탭을 툴바 스타일로 보여 준다.
///
/// 연결: 앱이 `SettingsEnvironment`를 만들어 한 번 `SettingsWindowController`를 만들고 보관한다.
/// 메뉴의 "설정…"은 `show()`를 부른다. 이미 열려 있으면 앞으로 가져온다.
/// 미리보기: `SettingsPreviewData.environment()`를 넘기면 시스템을 건드리지 않고 띄울 수 있다.
final class SettingsWindowController: NSWindowController {
    private let tabController = SettingsTabViewController()

    init(environment: SettingsEnvironment) {
        let window = NSWindow(contentViewController: tabController)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.surface
        super.init(window: window)

        tabController.tabStyle = .toolbar
        tabController.addTab(
            GeneralSettingsViewController(
                terminal: environment.terminal, launchAtLogin: environment.launchAtLogin, defaultViewer: environment.defaultViewer,
                updates: environment.updates, showSetupAssistant: environment.showSetupAssistant),
            symbol: "gearshape")
        tabController.addTab(AppearanceSettingsViewController(appearance: environment.appearance), symbol: "paintpalette")
        tabController.addTab(HotKeySettingsViewController(hotKeys: environment.hotKeys), symbol: "keyboard")
        tabController.addTab(SearchSettingsViewController(search: environment.search), symbol: "magnifyingglass")
        window.title = tabController.tabViewItems.first?.label ?? "설정"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 창을 보이고 앞으로 가져온다. 처음이면 화면 가운데에 둔다.
    func show() {
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func showSearch() {
        if let index = tabController.tabViewItems.firstIndex(where: { $0.viewController is SearchSettingsViewController }) {
            select(tabAt: index)
        }
        show()
    }

    /// 지정한 탭(0부터)으로 바꾼다.
    func select(tabAt index: Int) {
        guard tabController.tabViewItems.indices.contains(index) else { return }
        tabController.selectedTabViewItemIndex = index
        window?.title = tabController.tabViewItems[index].label
    }
}

/// 선택한 탭의 이름을 창 제목으로 쓴다(시스템 설정과 같은 방식).
private final class SettingsTabViewController: NSTabViewController {
    func addTab(_ controller: NSViewController, symbol: String) {
        let item = NSTabViewItem(viewController: controller)
        item.label = controller.title ?? ""
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.label)
        addTabViewItem(item)
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        view.window?.title = tabViewItem?.label ?? "설정"
    }
}
