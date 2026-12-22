import AppKit
import Quartz

extension NSWindow {
    /// 메뉴 막대의 명령(단축키)을 이 탐색 창이 받아도 되는지.
    ///
    /// 시트와 패널은 주 창이 될 수 없어서, 거기서 누른 ⌘⌫를 AppKit이 뒤의 탐색 창에 보낸다. 그대로 두면 퀵서치에서
    /// 검색어를 지우려다 뒤에서 선택한 파일이 휴지통으로 간다. 이 창을 거드는 패널(보기 옵션, 진행 상황, 이 창의 항목을
    /// 보여 주는 훑어보기)이 앞에 있을 때만 받는다. 패널이 아닌 창은 전체 화면의 도구 막대처럼 AppKit이 만든 이 창의 일부다.
    func acceptsMenuCommand(_ item: NSMenuItem, keyWindow: NSWindow? = NSApp.keyWindow) -> Bool {
        guard item.isInMainMenu else { return true }
        if attachedSheet != nil { return false }
        guard let key = keyWindow as? NSPanel, key !== self else { return true }
        if let preview = key as? QLPreviewPanel {
            guard let source = preview.currentController as? NSViewController, source.isViewLoaded else { return true }
            return source.view.window === self
        }
        return key.becomesKeyOnlyIfNeeded && !(key.firstResponder is NSText)
    }
}

private extension NSMenuItem {
    /// 문맥 메뉴의 항목은 false.
    var isInMainMenu: Bool {
        var menu = self.menu
        while let parent = menu?.supermenu { menu = parent }
        return menu != nil && menu === NSApp.mainMenu
    }
}
