import AppKit
import DachsniffCore

// MARK: - 문맥 메뉴와 꺼내기
//
// - 즐겨찾기: 새 탭에서 열기, 즐겨찾기에서 제거.
// - 볼륨: 새 탭에서 열기, 꺼낼 수 있으면 "“이름” 꺼내기"(행 끝의 단추와 같다). 실패하면 한국어 설명을 알린다.
// - 태그: 태그가 붙은 항목 보기. 사용자 태그는 목록에서 제거(파일에 붙은 태그는 그대로 둔다).
// - 사이드바에 포커스가 있을 때 ⌘E(파일 메뉴의 꺼내기)는 고른 볼륨 행을 꺼낸다. 아니면 활성 칸이 받는다.

extension SidebarViewController: NSMenuDelegate {
    /// 우클릭한 행에 맞춰 메뉴를 만든다. 묶음이나 빈 곳이면 메뉴가 비어 뜨지 않는다.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let item = item(atRow: outlineView.clickedRow) else { return }
        contextMenuItems(for: item).forEach(menu.addItem)
    }

    /// 행 하나의 문맥 메뉴 항목(스냅샷 시나리오도 쓴다).
    func contextMenuItems(for item: SidebarItem) -> [NSMenuItem] {
        if case .shortcut(let shortcut) = item.kind {
            let openItem = NSMenuItem(title: "열기", action: nil, keyEquivalent: "")
            MenuItemClosureTarget.attach(to: openItem) { [weak self] in self?.open(item) }
            guard case .smart(let smart) = shortcut else { return [openItem] }
            let remove = NSMenuItem(title: "스마트 폴더 제거", action: nil, keyEquivalent: "")
            MenuItemClosureTarget.attach(to: remove) { BrowserLibrary.shared.remove(smart) }
            return [openItem, remove]
        }
        if let tag = item.tag {
            var items = [makeMenuItem("“\(tag.name)” 태그가 붙은 항목 보기", action: #selector(showTaggedItems(_:)), object: item)]
            if tagCenter.customTags.contains(tag) {
                items.append(makeMenuItem("목록에서 제거", action: #selector(removeCustomTag(_:)), object: tag))
            }
            return items
        }
        guard let url = item.url else { return [] }
        var items = [makeMenuItem("새 탭에서 열기", action: #selector(openInNewTab(_:)), object: url)]
        if item.isFavorite {
            items.append(makeMenuItem("즐겨찾기에서 제거", action: #selector(removeFavorite(_:)), object: url))
        }
        if let volume = item.ejectableVolume {
            items.append(.separator())
            items.append(makeMenuItem(VolumeEjectTarget.menuTitle(for: [volume]), action: #selector(ejectMenuItem(_:)), object: item))
        }
        return items
    }

    private func makeMenuItem(_ title: String, action: Selector, object: Any) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.representedObject = object
        return menuItem
    }

    // MARK: - 동작

    @objc private func openInNewTab(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        onOpenInNewTab?(url)
    }

    @objc private func removeFavorite(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        favorites.remove(url)
    }

    @objc private func showTaggedItems(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? SidebarItem else { return }
        open(item)
    }

    @objc private func removeCustomTag(_ sender: NSMenuItem) {
        guard let tag = sender.representedObject as? FinderTag else { return }
        tagCenter.customTags.remove(tag)
    }

    @objc private func ejectMenuItem(_ sender: NSMenuItem) {
        guard let volume = (sender.representedObject as? SidebarItem)?.ejectableVolume else { return }
        VolumeEjectCommand.eject([volume], window: view.window)
    }

    /// 볼륨 행 끝의 꺼내기 단추.
    @objc func ejectButtonClicked(_ sender: NSButton) {
        guard let volume = item(atRow: outlineView.row(for: sender))?.ejectableVolume else { return }
        VolumeEjectCommand.eject([volume], window: view.window)
    }

    /// ⌘E(파일 메뉴의 꺼내기). 사이드바에 포커스가 있고 고른 행이 꺼낼 수 있는 볼륨일 때만 받는다.
    @objc func ejectVolumes(_ sender: Any?) {
        guard let volume = item(atRow: outlineView.selectedRow)?.ejectableVolume else { return NSSound.beep() }
        VolumeEjectCommand.eject([volume], window: view.window)
    }

    /// 고른 행이 꺼낼 볼륨이 아니면 ⌘E를 받지 않는다(응답자 체인을 따라 활성 칸으로 간다).
    override func responds(to aSelector: Selector!) -> Bool {
        if aSelector == #selector(ejectVolumes(_:)) {
            return item(atRow: outlineView.selectedRow)?.ejectableVolume != nil
        }
        return super.responds(to: aSelector)
    }
}

// MARK: - NSMenuItemValidation

extension SidebarViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(ejectVolumes(_:)) {
            let volume = item(atRow: outlineView.selectedRow)?.ejectableVolume
            menuItem.title = VolumeEjectTarget.menuTitle(for: volume.map { [$0] } ?? [])
            return volume != nil && view.window?.acceptsMenuCommand(menuItem) != false
        }
        return true
    }
}
