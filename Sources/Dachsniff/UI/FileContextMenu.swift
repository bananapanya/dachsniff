import AppKit
import DachsniffCore

/// 항목 문맥 메뉴(모든 보기 방식이 같이 쓴다). 열릴 때마다(`menuNeedsUpdate`) 지금 대상에 맞춰 다시 채운다.
///
/// 순서(Finder에 맞춤): 열기 · 다음으로 열기 · 새 탭/분할/터미널에서 열기 · 상위 폴더에서 보기 | 휴지통 |
/// 정보 가져오기 · 이름 변경 · 압축 · 복제 · 가상본 | 오려두기·복사하기·붙여넣기 | 공유 |
/// (iCloud 지금 다운로드 · 다운로드 항목 제거) (꺼내기) | 태그 점 · 태그… | 새 폴더 | 즐겨찾기 · Finder에서 보기 · 경로 복사.
///
/// 고정 항목은 탐색 화면의 선택자로 보내고 그 검사(`validateMenuItem`)가 켜고 끈다. 다음으로 열기·공유·태그는
/// 대상 URL을 들고 있는 항목을 새로 만든다. iCloud·꺼내기 줄은 해당될 때만 넣는다(`FileMenuPlan`).
@MainActor
final class FileContextMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private weak var browser: BrowserViewController?

    init(browser: BrowserViewController) {
        self.browser = browser
        super.init()
        menu.delegate = self
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    func menuDidClose(_ menu: NSMenu) {
        browser?.interactions.decorations.cancelCloudMenu()
    }

    /// 지금 대상으로 항목을 다시 만든다. 스냅샷 시나리오도 이것을 부른 뒤 `menu.update()`로 검사한다.
    func rebuild() {
        menu.removeAllItems()
        guard let browser else { return }
        let targets = browser.itemTargets
        let volumes = browser.ejectTargets(forContextMenu: true)
        let cloudSeparator = NSMenuItem.separator()
        let download = NSMenuItem(title: "지금 다운로드", action: #selector(BrowserViewController.downloadCloudItems(_:)), keyEquivalent: "")
        let evict = NSMenuItem(title: "다운로드 항목 제거", action: #selector(BrowserViewController.evictCloudItems(_:)), keyEquivalent: "")
        download.target = browser
        evict.target = browser
        // 메뉴를 다시 만들면 포인터 아래의 항목과 태그 점의 상태를 잃으므로 해당 줄만 보인다.
        let known = browser.interactions.decorations.menuCloudStates(for: targets) { states in
            if states.contains(where: \.canDownload) { download.isHidden = false; download.isEnabled = true }
            if states.contains(where: \.canEvict) { evict.isHidden = false; evict.isEnabled = true }
            if !download.isHidden || !evict.isHidden { cloudSeparator.isHidden = false }
        }
        let plan = FileMenuPlan(itemCount: targets.count, cloud: known, ejectVolumes: volumes)
        let window = browser.view.window

        add("열기", #selector(BrowserViewController.openSelection(_:)))
        menu.addItem(Self.disabledUnless(plan.enablesItemCommands, OpenWithMenu.menuItem(for: targets, window: window)))
        add("새 탭에서 열기", #selector(BrowserViewController.openSelectionInNewTab(_:)))
        add("오른쪽 패널에서 열기", #selector(BrowserViewController.openSelectionInSplit(_:)))
        if targets.count == 1, let item = browser.activeView.actionItems.first {
            if item.isPackage { add("패키지 내용 보기", #selector(BrowserViewController.showPackageContents(_:))) }
            if item.isLink { add("원본 보기", #selector(BrowserViewController.revealOriginal(_:))) }
        }
        add("터미널에서 열기", #selector(BrowserViewController.openTerminalForSelection(_:)))
        // 검색 결과에서만 보인다(검사에서 숨긴다).
        add("상위 폴더에서 보기", #selector(BrowserViewController.revealInEnclosingFolder(_:)))
        menu.addItem(.separator())
        add("휴지통으로 이동", #selector(BrowserViewController.moveSelectedItemsToTrash(_:)))
        menu.addItem(.separator())
        add("정보 가져오기", #selector(BrowserViewController.getInfo(_:)))
        add("이름 변경", #selector(BrowserViewController.renameSelectedItem(_:)))
        if browser.canExtract { menu.addItem(FileCreationMenu.extract(browser)) }
        add("압축", #selector(BrowserViewController.compressSelectedItems(_:)))
        add("복제", #selector(BrowserViewController.duplicateSelectedItems(_:)))
        add("가상본 만들기", #selector(BrowserViewController.makeAliasOfSelectedItems(_:)))
        menu.addItem(.separator())
        add("오려두기", #selector(BrowserViewController.cut(_:)))
        add("복사하기", #selector(BrowserViewController.copy(_:)))
        add("붙여넣기", #selector(BrowserViewController.paste(_:)))
        if !targets.isEmpty, let owner = window?.windowController as? BrowserWindowController,
           owner.layout.paneCount > 1, owner.activeBrowser === browser {
            menu.addItem(withTitle: "다른 패널에 복사", action: #selector(BrowserWindowController.copyToOtherPane(_:)), keyEquivalent: "").target = owner
            menu.addItem(withTitle: "다른 패널로 이동", action: #selector(BrowserWindowController.moveToOtherPane(_:)), keyEquivalent: "").target = owner
        }
        if let owner = window?.windowController as? BrowserWindowController, owner.activeBrowser === browser,
           owner.selectedFolders.count == 2 {
            menu.addItem(withTitle: "두 폴더 비교", action: #selector(BrowserWindowController.compareFolders(_:)), keyEquivalent: "").target = owner
        }
        menu.addItem(.separator())
        menu.addItem(Self.disabledUnless(plan.enablesItemCommands, ShareMenu.submenuItem(for: targets)))
        cloudSeparator.isHidden = !plan.showsCloudSection && plan.ejectTitle == nil
        download.isHidden = !plan.showsDownload
        evict.isHidden = !plan.showsEvict
        menu.addItem(cloudSeparator)
        menu.addItem(download)
        menu.addItem(evict)
        if let title = plan.ejectTitle { add(title, #selector(BrowserViewController.ejectVolumes(_:))) }
        let tagItems = TagMenuSection.makeItems(for: targets, decorations: browser.interactions.decorations)
        if !tagItems.isEmpty {
            menu.addItem(.separator())
            tagItems.forEach(menu.addItem)
        }
        menu.addItem(.separator())
        menu.addItem(FileCreationMenu.make(browser))
        if browser.groupingParent != nil { add("선택 항목으로 새 폴더…", #selector(BrowserViewController.groupSelection(_:))) }
        add("새 폴더", #selector(BrowserViewController.newFolderInCurrentDirectory(_:)))
        menu.addItem(.separator())
        add("즐겨찾기에 추가", #selector(BrowserViewController.addToFavorites(_:)))
        add("Finder에서 보기", #selector(BrowserViewController.revealInFinder(_:)))
        add("경로 복사", #selector(BrowserViewController.copyPath(_:)))
    }

    // MARK: - 내부

    private func add(_ title: String, _ action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = browser
        menu.addItem(item)
    }

    /// 하위 메뉴 항목은 자동 켜기에서 늘 켜지므로, 대상이 없으면 빈 하위 메뉴 대신 꺼진 항목으로 바꾼다.
    static func disabledUnless(_ enabled: Bool, _ item: NSMenuItem) -> NSMenuItem {
        guard !enabled else { return item }
        let placeholder = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
        placeholder.isEnabled = false
        return placeholder
    }
}
