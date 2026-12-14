import AppKit
import DachsniffCore

/// 파일 메뉴에서 대상 항목에 따라 바뀌는 부분: 다음으로 열기, 공유, 태그 점 줄과 "태그…".
///
/// 메뉴가 열릴 때(`menuNeedsUpdate`) 맨 앞 탐색 창의 활성 칸에서 대상(선택 항목)을 묻고 그 항목들을 새로 만든다.
/// 고정 항목(정보 가져오기, 꺼내기 등)은 응답자 체인과 검사가 맡는다. 대상이 없으면 하위 메뉴 항목을 끈다.
@MainActor
final class FileMenuController: NSObject, NSMenuDelegate {
    let openWithItem = NSMenuItem(title: "다음으로 열기", action: nil, keyEquivalent: "")
    let shareItem = NSMenuItem(title: "공유", action: nil, keyEquivalent: "")
    let packageItem = NSMenuItem(title: "패키지 내용 보기", action: #selector(BrowserViewController.showPackageContents(_:)), keyEquivalent: "")
    let originalItem = NSMenuItem(title: "원본 보기", action: #selector(BrowserViewController.revealOriginal(_:)), keyEquivalent: "")
    let extractItem = FileCreationMenu.extract()
    /// 공유와 태그를 한데 묶고 뒤에 구분선을 둔다.
    let tagAnchor = NSMenuItem.separator()
    private static let tagIdentifier = NSUserInterfaceItemIdentifier("fileMenu.tags")

    /// 대상을 물을 탐색 화면. 기본은 맨 앞(main) 탐색 창의 활성 칸.
    var browserProvider: () -> BrowserViewController? = {
        (NSApp.mainWindow?.windowController as? BrowserWindowController)?.activeBrowser
    }

    override init() {
        super.init()
        update(browser: nil)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let browser = browserProvider()
        update(browser: browser?.isEditingText == false ? browser : nil)
    }

    /// 대상에 맞춰 하위 메뉴와 태그 항목을 다시 만든다.
    private func update(browser: BrowserViewController?) {
        let items = browser?.activeView.actionItems ?? []
        let single = items.count == 1 ? items.first : nil
        packageItem.isHidden = single?.isPackage != true || single?.isDirectory != true
        originalItem.isHidden = single?.isLink != true
        extractItem.isHidden = !BrowserViewController.canExtract(items)
        let targets = items.map(\.url)
        // AppKit은 하위 메뉴가 붙어 있으면 항상 켠다. 선택이 없을 때는 하위 메뉴도 뗀다.
        openWithItem.submenu = targets.isEmpty ? nil : OpenWithMenu(urls: targets, window: browser?.view.window)
        openWithItem.isEnabled = !targets.isEmpty
        let files = targets.compactMap { $0.isFileURL ? $0 as NSURL : nil }
        shareItem.submenu = files.isEmpty ? nil : ShareSubmenu(items: files)
        shareItem.isEnabled = !files.isEmpty

        guard let menu = tagAnchor.menu else { return }
        for item in menu.items where item.identifier == Self.tagIdentifier {
            menu.removeItem(item)
        }
        var index = menu.index(of: tagAnchor)
        let tagItems = TagMenuSection.makeItems(for: targets, decorations: browser?.interactions.decorations)
        for item in tagItems {
            item.identifier = Self.tagIdentifier
            menu.insertItem(item, at: index)
            index += 1
        }
    }
}
