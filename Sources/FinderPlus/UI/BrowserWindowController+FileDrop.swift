import AppKit
import FinderPlusCore

// MARK: - 탭·사이드바에 파일 놓기
//
// 목록 안에 놓는 것은 각 탐색 화면이 처리한다. 여기서는 목록 밖의 놓을 곳을 잇는다:
// - 탭에 놓으면 그 탭의 폴더로. 그 탭의 탐색 화면이 있으면 그 화면이 작업을 넣어, 끝난 뒤 결과를 선택한다.
// - 사이드바의 즐겨찾기·볼륨 행 위에 놓으면 그 폴더로(행 사이에 놓으면 즐겨찾기 추가: 사이드바가 처리).

extension BrowserWindowController {
    func bindFileDrops() {
        paneArea.onDropFilesOnTab = { [weak self] urls, tabID, intent in
            self?.dropFiles(urls, onTab: tabID, intent: intent)
        }
        sidebar.onDropFiles = { [weak self] urls, folder, intent in
            guard let self else { return }
            self.fileOperations.perform(.transfer(urls, into: folder, intent: intent), window: self.window)
        }
    }

    private func dropFiles(_ urls: [URL], onTab tabID: UUID, intent: TransferIntent) {
        guard let folder = layout.tab(id: tabID)?.url else { return }
        if let browser = paneArea.browser(forTab: tabID) {
            browser.transfer(urls, into: folder, intent: intent)
        } else {
            fileOperations.perform(.transfer(urls, into: folder, intent: intent), window: window)
        }
    }
}
