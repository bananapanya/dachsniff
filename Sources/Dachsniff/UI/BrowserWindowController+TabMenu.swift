import AppKit
import DachsniffCore

// MARK: - 탭 문맥 메뉴와 "탭을 새 창으로 옮기기"
//
// 문맥 메뉴는 오른쪽 클릭한 탭에, 윈도우 메뉴의 항목은 활성 칸의 선택된 탭에 한다.
// 새 창으로 옮기기는 창의 탭이 하나뿐이면 꺼진다(옮겨도 같은 창이 하나 더 생길 뿐이다).

extension BrowserWindowController {
    /// 탭의 오른쪽 클릭 메뉴. 항목의 켜짐은 만들 때 정한다(메뉴가 떠 있는 동안 레이아웃은 바뀌지 않는다).
    func tabContextMenu(for tabID: UUID) -> NSMenu? {
        guard let pane = layout.pane(containingTab: tabID) else { return nil }
        let menu = NSMenu(title: "탭")
        menu.autoenablesItems = false
        menu.addItem(menuItem("탭 닫기", enabled: true) { [weak self] in self?.closeTab(tabID) })
        menu.addItem(menuItem("다른 탭 닫기", enabled: pane.tabs.count > 1) { [weak self] in
            self?.closeOtherTabs(than: tabID)
        })
        menu.addItem(.separator())
        menu.addItem(menuItem("새 창으로 옮기기", enabled: canMoveTabToNewWindow) { [weak self] in
            self?.moveTabToNewWindow(tabID)
        })
        menu.addItem(menuItem("오른쪽으로 분할해 옮기기", enabled: layout.canDropTab(tabID, onPane: pane.id, zone: .right)) {
            [weak self] in self?.dropTab(tabID, on: .content(paneID: pane.id, zone: .right))
        })
        menu.addItem(menuItem("아래로 분할해 옮기기", enabled: layout.canDropTab(tabID, onPane: pane.id, zone: .bottom)) {
            [weak self] in self?.dropTab(tabID, on: .content(paneID: pane.id, zone: .bottom))
        })
        return menu
    }

    /// 탭을 새 창으로 옮길 수 있는지. 창의 탭이 하나뿐이면 옮길 이유가 없다.
    var canMoveTabToNewWindow: Bool {
        layout.tabCount > 1 && tabTransfer != nil
    }

    /// 윈도우 메뉴 "탭을 새 창으로 옮기기": 활성 칸의 선택된 탭.
    @objc func moveActiveTabToNewWindow(_ sender: Any?) {
        moveTabToNewWindow(layout.activeTab.id)
    }

    func moveTabToNewWindow(_ tabID: UUID) {
        guard canMoveTabToNewWindow else {
            NSSound.beep()
            return
        }
        tabTransfer?.moveTabToNewWindow(tabID, from: self)
    }

    /// 탭이 든 칸에서 그 탭만 남기고 닫는다(창의 다른 칸은 그대로).
    func closeOtherTabs(than tabID: UUID) {
        guard let pane = layout.pane(containingTab: tabID) else { return }
        for tab in pane.tabs where tab.id != tabID { closedTabs.remember(tab.id, in: layout) }
        update { layout in
            for tab in pane.tabs where tab.id != tabID {
                layout.closeTab(tab.id)
            }
            layout.selectTab(tabID)
            layout.activatePane(pane.id)
        }
        focusActiveBrowser()
    }

    private func menuItem(_ title: String, enabled: Bool, action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        MenuItemClosureTarget.attach(to: item, handler: action)
        item.isEnabled = enabled
        return item
    }
}
