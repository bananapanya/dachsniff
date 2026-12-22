import AppKit
import DachsniffCore

// MARK: - 열기 요청과 꺼낸 볼륨
//
// - 다른 앱이 보낸 "폴더 열기"·"Finder에서 보기"는 활성 칸의 새 탭으로 연다(`openInNewTab(_:selecting:)`).
// - 볼륨이 해제되면 그 볼륨 안을 보던 탭은 모두 홈으로 간다(보이지 않는 탭은 모델만 바꾼다).
// - 볼륨이 붙으면 그 볼륨 안을 보던 탭을 다시 읽는다.

extension BrowserWindowController {
    /// 활성 칸에 새 탭으로 `folder`를 열고 앞으로 가져온다. `items`가 있으면 읽은 뒤 그 항목들을 선택한다.
    func openInNewTab(_ folder: URL, selecting items: [URL] = []) {
        update {
            $0.addTab(url: folder.standardizedFileURL, toPane: $0.activePaneID)
            $0.activatePane($0.activePaneID)
        }
        if !items.isEmpty { activeBrowser?.select(afterLoading: items) }
        focusActiveBrowser()
    }

    /// `volume` 안을 보는 탭을 다시 읽는다. 아직 한 번도 보이지 않은 탭은 처음 보일 때 읽는다.
    func reloadTabs(in volume: URL) {
        let volumePath = volume.standardizedFileURL.path
        for tab in layout.panes.flatMap(\.tabs) where VolumeEjectTarget.isSame(tab.url.standardizedFileURL.path, orInside: volumePath) {
            guard let browser = paneArea.browser(forTab: tab.id), !browser.defersListing() else { continue }
            browser.reload()
        }
    }

    /// `volume` 안을 보던 탭을 모두 `home`으로 옮긴다. 옮긴 탭 수를 돌려준다.
    @discardableResult
    func leaveVolume(_ volume: URL, home: URL) -> Int {
        let volumePath = volume.standardizedFileURL.path
        var moved = 0
        for pane in layout.panes {
            for tab in pane.tabs where VolumeEjectTarget.isSame(tab.url.standardizedFileURL.path, orInside: volumePath) {
                moved += 1
                if let browser = paneArea.browser(forTab: tab.id) {
                    browser.navigate(to: home)
                } else {
                    update { $0.updateTabURL(tab.id, to: home) }
                }
            }
        }
        return moved
    }
}
