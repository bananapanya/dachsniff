import AppKit
import DachsniffCore

// MARK: - 메뉴 명령 (탭, 분할, 사이드바)
//
// 선택자 이름은 `NSWindow`의 기본 탭 액션(`selectNextTab:` 등)과 겹치지 않게 짓는다.
// 겹치면 창이 먼저 받아 버린다.

extension BrowserWindowController {
    // MARK: - 탭

    @objc func newBrowserTab(_ sender: Any?) {
        newTab(inPane: layout.activePaneID)
    }

    @objc func reopenClosedTab(_ sender: Any?) {
        guard !closedTabs.isEmpty else { return }
        update { closedTabs.reopen(in: &$0) }
        focusActiveBrowser()
    }

    /// 태그나 업데이트 창처럼 주 창이 되지 않는 패널이 앞에 있으면 뒤의 탭 대신 그 패널을 닫는다.
    @objc func closeBrowserTab(_ sender: Any?) {
        if let key = NSApp.keyWindow as? NSPanel, key !== window {
            key.performClose(sender)
            return
        }
        closeTab(layout.activeTab.id)
    }

    @objc func showNextBrowserTab(_ sender: Any?) {
        guard update({ $0.selectNextTab() }) else { return }
        focusActiveBrowser()
    }

    @objc func showPreviousBrowserTab(_ sender: Any?) {
        guard update({ $0.selectPreviousTab() }) else { return }
        focusActiveBrowser()
    }

    /// 메뉴 항목의 `tag`가 번호(1–9)다.
    @objc func selectBrowserTabByNumber(_ sender: Any?) {
        guard let number = (sender as? NSMenuItem)?.tag,
              let tab = layout.tab(forShortcutNumber: number) else { return }
        selectTab(tab.id)
    }

    // MARK: - 분할

    @objc func splitPaneRight(_ sender: Any?) {
        splitActivePane(axis: .sideBySide)
    }

    @objc func splitPaneDown(_ sender: Any?) {
        splitActivePane(axis: .stacked)
    }

    @objc func closeActivePane(_ sender: Any?) {
        if layout.paneCount > 1 {
            for tab in layout.activePane.tabs { closedTabs.remember(tab.id, in: layout) }
        }
        guard update({ $0.closePane($0.activePaneID) }) == .closed else {
            NSSound.beep()
            return
        }
        focusActiveBrowser()
    }

    @objc func focusNextPane(_ sender: Any?) {
        update { $0.activateNextPane() }
        focusActiveBrowser()
    }

    @objc func focusPreviousPane(_ sender: Any?) {
        update { $0.activatePreviousPane() }
        focusActiveBrowser()
    }

    @objc func equalizePaneSizes(_ sender: Any?) {
        update { $0.equalizeAllFractions() }
    }

    /// 새 칸은 활성 칸과 같은 폴더로 열고 활성이 된다.
    private func splitActivePane(axis: SplitAxis) {
        update { $0.splitPane($0.activePaneID, axis: axis, url: $0.activeTab.url) }
        focusActiveBrowser()
    }

    // MARK: - 사이드바

    @objc func toggleSidebarVisibility(_ sender: Any?) {
        splitController.toggleSidebarVisibility()
    }
}

// MARK: - NSMenuItemValidation

extension BrowserWindowController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return true }
        if action == #selector(closeBrowserTab(_:)) { return window?.attachedSheet == nil }
        guard window?.acceptsMenuCommand(menuItem) != false else { return false }

        switch action {
        case #selector(copyToOtherPane(_:)), #selector(moveToOtherPane(_:)):
            return validatePaneTransfer(menuItem)
        case #selector(reopenClosedTab(_:)):
            return !closedTabs.isEmpty
        case #selector(showNextBrowserTab(_:)), #selector(showPreviousBrowserTab(_:)):
            return layout.activePane.tabs.count > 1
        case #selector(selectBrowserTabByNumber(_:)):
            return layout.tab(forShortcutNumber: menuItem.tag) != nil
        case #selector(moveActiveTabToNewWindow(_:)):
            return canMoveTabToNewWindow
        case #selector(closeActivePane(_:)), #selector(focusNextPane(_:)), #selector(focusPreviousPane(_:)):
            return layout.paneCount > 1
        case #selector(equalizePaneSizes(_:)):
            return layout.hasSplits
        case #selector(toggleSidebarVisibility(_:)):
            menuItem.title = splitController.isSidebarVisible ? "사이드바 가리기" : "사이드바 표시"
            return true
        default:
            return true
        }
    }
}
