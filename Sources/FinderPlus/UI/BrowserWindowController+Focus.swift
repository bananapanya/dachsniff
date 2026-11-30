import AppKit
import FinderPlusCore

// MARK: - 활성 칸과 포커스
//
// 규칙:
// - 칸 안을 누르거나 칸 안의 뷰가 포커스를 받으면 그 칸이 활성이 된다.
// - 활성 칸이 바뀌었는데 포커스가 다른 칸에 남아 있으면 활성 칸의 목록으로 옮긴다
//   (탭 막대는 포커스를 받지 않으므로 탭을 눌러도 포커스가 따라오지 않는다).
// - 포커스가 사이드바에 있어도 탐색 메뉴는 활성 칸으로 간다(`BrowserWindow.fallbackActionTarget`).

extension BrowserWindowController {
    func bindWindow(_ window: BrowserWindow) {
        window.onMouseDown = { [weak self] point in
            guard let self, !self.isDivider(at: point),
                  let paneID = self.paneArea.paneID(atWindowPoint: point) else { return }
            self.activate(paneID)
        }
        window.onMouseDownHandled = { [weak self] point in
            guard let self, !self.isDivider(at: point),
                  self.paneArea.paneID(atWindowPoint: point) != nil else { return }
            self.moveFocusIntoActivePane()
        }
        window.onFirstResponderChange = { [weak self] responder in
            guard let self, let view = responder as? NSView,
                  let paneID = self.paneArea.paneID(containing: view) else { return }
            self.activate(paneID)
        }
        window.fallbackActionTarget = { [weak self] in
            self?.activeBrowser
        }
        window.onControlTab = { [weak self] backwards in
            if backwards {
                self?.showPreviousBrowserTab(nil)
            } else {
                self?.showNextBrowserTab(nil)
            }
        }
    }

    /// 활성 칸의 목록에 포커스를 준다.
    func focusActiveBrowser() {
        activeBrowser?.focus()
    }

    /// 칸을 뷰에서 빼고 다시 넣으면 포커스가 창으로 빠진다. 그때 활성 칸으로 돌려준다.
    func restoreFocusIfLost() {
        guard let window, window.firstResponder == nil || window.firstResponder === window else { return }
        focusActiveBrowser()
    }

    /// 칸 사이 구분선을 누른 것인지. 구분선을 끌 때는 활성 칸과 포커스를 바꾸지 않는다.
    private func isDivider(at windowPoint: NSPoint) -> Bool {
        window?.contentView?.hitTest(windowPoint) is PaneSplitView
    }

    private func activate(_ paneID: UUID) {
        guard paneID != layout.activePaneID else { return }
        update { $0.activatePane(paneID) }
    }

    /// 칸 영역을 누른 뒤 포커스가 활성 칸 밖(다른 칸, 사이드바)에 남았으면 활성 칸의 목록으로 옮긴다.
    private func moveFocusIntoActivePane() {
        if let responder = window?.firstResponder as? NSView,
           paneArea.paneID(containing: responder) == layout.activePaneID {
            return
        }
        focusActiveBrowser()
    }
}
