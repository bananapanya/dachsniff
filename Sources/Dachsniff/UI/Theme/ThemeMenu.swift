import AppKit
import DachsniffCore

/// 보기 메뉴의 "테마"와 "모양" 하위 메뉴. 설정 창을 열지 않고 바꿀 수 있게 한다.
/// 항목은 `ThemeManager.shared`가 받고, 메뉴가 열릴 때 지금 값에 체크 표시를 한다.
enum ThemeMenu {
    static func themeItem() -> NSMenuItem {
        submenu("테마", items: ThemeID.allCases.map { id in
            item(id.title, #selector(ThemeManager.selectTheme(_:)), id.rawValue)
        })
    }

    static func appearanceItem() -> NSMenuItem {
        submenu("모양", items: AppearanceMode.allCases.map { mode in
            item(mode.title, #selector(ThemeManager.selectAppearanceMode(_:)), mode.rawValue)
        })
    }

    private static func submenu(_ title: String, items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }

    private static func item(_ title: String, _ action: Selector, _ value: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = ThemeManager.shared
        item.representedObject = value
        return item
    }
}
