import AppKit

/// 탭 막대의 빠른 메뉴. 메뉴를 열기 전 클릭한 칸이 활성화되므로 윈도우 메뉴와 같은 명령을 쓴다.
final class TabMenuButton: ToolbarButton {
    private let makeMenu: () -> NSMenu

    init(symbol: String, label: String, makeMenu: @escaping () -> NSMenu) {
        self.makeMenu = makeMenu
        super.init(symbol: symbol, label: label, pointSize: 13, weight: .medium, size: NSSize(width: 28, height: 26))
        shape = .rounded(9)
        target = self
        action = #selector(showMenu)
        setAccessibilityRole(.popUpButton)
    }

    @objc private func showMenu() {
        let menu = makeMenu()
        let origin = NSPoint(x: bounds.maxX - menu.size.width, y: isFlipped ? bounds.maxY + 4 : -4)
        menu.popUp(positioning: nil, at: origin, in: self)
    }

    static func layoutMenu() -> NSMenu {
        let menu = NSMenu(title: "창 배치")
        menu.addItem(MainMenuBuilder.commandItem("사이드바 보기", #selector(BrowserWindowController.toggleSidebarVisibility(_:)), "s", [.command, .control]))
        menu.addItem(MainMenuBuilder.commandItem("미리보기 보기", #selector(BrowserViewController.togglePreviewPane(_:)), "p", [.command, .shift]))
        menu.addItem(.separator())
        MainMenuBuilder.addPaneCommands(to: menu)
        return menu
    }
}
