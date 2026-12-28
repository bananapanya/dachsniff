import AppKit
import DachsniffCore

/// 보기 메뉴와 탭 막대가 같은 선택 동작과 체크 표시를 쓴다.
enum ThemeMenu {
    static func quickMenu() -> NSMenu {
        let menu = NSMenu(title: "테마와 재질")
        menu.addItem(appearanceItem())
        menu.addItem(materialItem())
        menu.addItem(.separator())
        themeItems().forEach(menu.addItem)
        return menu
    }

    static func themeItem() -> NSMenuItem {
        submenu("테마", symbol: "paintpalette", items: themeItems())
    }

    private static func themeItems() -> [NSMenuItem] {
        ThemeID.allCases.map { id in
            let choice = item(id.title, #selector(ThemeManager.selectTheme(_:)), id.rawValue)
            choice.setAlwaysVisibleImage(NSImage(size: NSSize(width: 16, height: 16), flipped: false) { bounds in
                let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ThemeManager.color(.accent, of: id, isDark: dark).setFill()
                NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
                ThemeManager.color(.sidebar, of: id, isDark: dark).setFill()
                NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4)).fill()
                return true
            })
            return choice
        }
    }

    static func appearanceItem() -> NSMenuItem {
        submenu("모양", symbol: "circle.lefthalf.filled", items: AppearanceMode.allCases.map { mode in
            item(mode.title, #selector(ThemeManager.selectAppearanceMode(_:)), mode.rawValue)
        })
    }

    static func materialItem() -> NSMenuItem {
        submenu("재질", symbol: "square.3.layers.3d", items: ThemeMaterial.allCases.map { material in
            item(material.title, #selector(ThemeManager.selectMaterial(_:)), material.rawValue)
        })
    }

    private static func submenu(_ title: String, symbol: String, items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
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
