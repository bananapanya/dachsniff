import AppKit
import FinderPlusCore

/// 파일 메뉴에서 대상 항목에 따라 바뀌는 부분: 다음으로 열기, 공유, 태그 점 줄과 "태그…".
///
/// 메뉴가 열릴 때(`menuNeedsUpdate`) 맨 앞 탐색 창의 활성 칸에서 대상(선택 항목)을 묻고 그 항목들을 새로 만든다.
/// 고정 항목(정보 가져오기, 꺼내기 등)은 응답자 체인과 검사가 맡는다. 대상이 없으면 하위 메뉴 항목을 끈다.
@MainActor
final class FileMenuController: NSObject, NSMenuDelegate {
    let openWithItem = NSMenuItem(title: "다음으로 열기", action: nil, keyEquivalent: "")
    let shareItem = NSMenuItem(title: "공유", action: nil, keyEquivalent: "")
    /// 태그 부분 앞의 구분선. 태그 항목은 이 뒤에 넣는다.
    let tagAnchor = NSMenuItem.separator()
    private static let tagIdentifier = NSUserInterfaceItemIdentifier("fileMenu.tags")

    /// 대상을 물을 탐색 화면. 기본은 맨 앞(main) 탐색 창의 활성 칸.
    var browserProvider: () -> BrowserViewController? = {
        (NSApp.mainWindow?.windowController as? BrowserWindowController)?.activeBrowser
    }

    override init() {
        super.init()
        update(targets: [], window: nil)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let browser = browserProvider()
        let targets = browser?.isEditingText == false ? browser?.itemTargets ?? [] : []
        update(targets: targets, window: browser?.view.window)
    }

    /// 대상에 맞춰 하위 메뉴와 태그 항목을 다시 만든다.
    func update(targets: [URL], window: NSWindow?) {
        let enabled = !targets.isEmpty
        openWithItem.submenu = enabled ? OpenWithMenu(urls: targets, window: window) : Self.emptySubmenu("다음으로 열기")
        let files = targets.filter(\.isFileURL).map { $0 as NSURL }
        shareItem.submenu = files.isEmpty ? Self.emptySubmenu("공유") : ShareSubmenu(items: files)

        guard let menu = tagAnchor.menu else { return }
        for item in menu.items where item.identifier == Self.tagIdentifier {
            menu.removeItem(item)
        }
        var index = menu.index(of: tagAnchor) + 1
        var tagItems = TagMenuSection.makeItems(for: targets)
        if !tagItems.isEmpty { tagItems.append(.separator()) }
        for item in tagItems {
            item.identifier = Self.tagIdentifier
            menu.insertItem(item, at: index)
            index += 1
        }
    }

    /// 대상이 없을 때의 하위 메뉴(꺼진 안내 한 줄). 하위 메뉴가 있는 항목은 자동 켜기에서 늘 켜지므로 이렇게 알린다.
    private static func emptySubmenu(_ title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        let none = NSMenuItem(title: "선택한 항목 없음", action: nil, keyEquivalent: "")
        none.isEnabled = false
        menu.addItem(none)
        return menu
    }
}
