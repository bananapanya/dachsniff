import AppKit
import DachsniffCore

// MARK: - 탐색 화면 만들기·연결
//
// 탐색 화면의 콜백은 탭 id와 이 창을 붙잡는다. 탭을 다른 창으로 옮기면 받는 창이 `bindBrowser`로 다시 연결한다.

extension BrowserWindowController {
    /// 탭을 처음 보여 줄 때 그 탭의 탐색 화면을 만든다.
    func makeBrowser(for tab: PaneTab) -> BrowserViewController {
        let browser = BrowserViewController(startURL: tab.url)
        browser.fileOperations = fileOperations
        browser.searchIndex = searchIndex
        bindBrowser(browser, forTab: tab.id)
        return browser
    }

    /// 다른 창에서 온 탐색 화면을 이 창의 탭 화면으로 넣는다. 다음 `update`(또는 첫 그리기)에서 보인다.
    func adoptBrowser(_ browser: BrowserViewController, forTab tabID: UUID) {
        bindBrowser(browser, forTab: tabID)
        paneArea.adoptBrowser(browser, forTab: tabID)
    }

    /// 탐색 화면이 보내는 요청(이동, 새 탭·분할에서 열기, 즐겨찾기, 볼륨 목록)을 이 창으로 잇는다.
    /// 파일 작업 창구와 퀵서치 색인은 앱에 하나라 다시 넣지 않는다.
    private func bindBrowser(_ browser: BrowserViewController, forTab tabID: UUID) {
        browser.onNavigate = { [weak self] url in self?.tab(tabID, didNavigateTo: url) }
        browser.onOpenInNewTab = { [weak self] url in self?.openInNewTab(url, besideTab: tabID) }
        browser.onOpenInSplit = { [weak self] url in self?.openInSplit(url, besideTab: tabID) }
        browser.onAddToFavorites = { [weak self, weak browser] url in
            guard let self, !self.favorites.contains(url) else { return }
            if !self.favorites.add(url) { browser?.statusLabel.stringValue = "이 폴더를 즐겨찾기에 추가할 수 없습니다." }
        }
        // 메뉴를 열 때는 현재 폴더나 탐색 가능한 선택 폴더만 후보에 오른다. 실제 추가 때 저장소가 다시 검증한다.
        browser.canAddToFavorites = { [weak self] url in
            guard let self, !self.favorites.contains(url) else { return false }
            return self.sidebar.displayCache.existsForMenu(url)
        }
        browser.volumeProvider = { [weak self] in self?.sidebar.volumeMonitor.volumes ?? [] }
    }

    // MARK: - 탐색 화면의 요청

    private func tab(_ tabID: UUID, didNavigateTo url: URL) {
        guard let current = layout.tab(id: tabID)?.url,
              current.standardizedFileURL.path != url.standardizedFileURL.path else { return }
        update { $0.updateTabURL(tabID, to: url) }
    }

    private func openInNewTab(_ url: URL, besideTab tabID: UUID) {
        guard let pane = layout.pane(containingTab: tabID) else { return }
        update {
            $0.addTab(url: url, toPane: pane.id)
            $0.activatePane(pane.id)
        }
        focusActiveBrowser()
    }

    private func openInSplit(_ url: URL, besideTab tabID: UUID) {
        guard let pane = layout.pane(containingTab: tabID) else { return }
        update { $0.splitPane(pane.id, axis: .sideBySide, url: url) }
        focusActiveBrowser()
    }
}
