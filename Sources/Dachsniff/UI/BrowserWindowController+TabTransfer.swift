import AppKit
import DachsniffCore

/// 끌어 온 탭을 놓을 곳.
enum TabDropTarget: Equatable {
    /// 칸의 탭 막대. `index`는 탭 사이 위치(0...탭 수, 같은 칸의 탭이면 끌고 있는 탭도 센다).
    case tabBar(paneID: UUID, index: Int)
    /// 칸의 내용 영역. 가장자리면 새 칸, 가운데면 그 칸으로.
    case content(paneID: UUID, zone: PaneDropZone)

    var paneID: UUID {
        switch self {
        case .tabBar(let paneID, _), .content(let paneID, _): return paneID
        }
    }
}

/// 창 사이에서 탭을 옮기는 곳. 모든 창을 아는 `WorkspaceCoordinator`가 맡는다.
protocol TabTransferRouting: AnyObject {
    /// 다른 창의 탭이라 `destination`으로 옮겨 올 수 있는지.
    func canTransferTab(_ tabID: UUID, to destination: BrowserWindowController) -> Bool
    /// 다른 창의 탭을 `destination`의 `target`으로 옮긴다(탐색 화면째로). 옮겼으면 true.
    func transferTab(_ tabID: UUID, to destination: BrowserWindowController, at target: TabDropTarget) -> Bool
    /// 탭을 떼어 새 창으로 옮긴다(문맥 메뉴·윈도우 메뉴). 원래 창 옆에 겹쳐 놓는다.
    func moveTabToNewWindow(_ tabID: UUID, from source: BrowserWindowController)
}

// MARK: - 탭 끌어 놓기
//
// 같은 창의 탭은 여기서 모델을 바꾼다. 다른 창의 탭은 `tabTransfer`가 원래 창에서 떼어(`detachTabForTransfer`)
// 이 창에 넣는다(`receiveTab`). 탭 id와 탐색 화면이 그대로 가므로 이력·선택·스크롤 위치·보기 방식이 남는다.

extension BrowserWindowController {
    /// 탭 막대가 받을 탭인지: 이 창의 탭이거나, 다른 창에서 옮겨 올 수 있는 탭.
    func canAcceptTab(_ tabID: UUID) -> Bool {
        layout.tab(id: tabID) != nil || tabTransfer?.canTransferTab(tabID, to: self) == true
    }

    /// `target`에 놓을 수 있는지. 내용 영역은 놓아도 바뀌는 것이 없으면 false(`PaneLayout.canDropTab`).
    func canDropTab(_ tabID: UUID, on target: TabDropTarget) -> Bool {
        guard layout.pane(id: target.paneID) != nil else { return false }
        guard layout.tab(id: tabID) != nil else { return tabTransfer?.canTransferTab(tabID, to: self) == true }
        switch target {
        case .tabBar: return true
        case .content(let paneID, let zone): return layout.canDropTab(tabID, onPane: paneID, zone: zone)
        }
    }

    /// 탭을 놓는다. 탭이 들어간 칸이 활성이 되고 포커스를 받는다. 바뀐 것이 있으면 true.
    @discardableResult
    func dropTab(_ tabID: UUID, on target: TabDropTarget) -> Bool {
        guard layout.tab(id: tabID) != nil else {
            return tabTransfer?.transferTab(tabID, to: self, at: target) ?? false
        }
        let dropped: Bool
        switch target {
        case .tabBar(let paneID, let index):
            dropped = update { $0.dropTab(tabID, onPane: paneID, insertionIndex: index) } != .notFound
        case .content(let paneID, let zone):
            dropped = update { $0.dropTab(tabID, onPane: paneID, zone: zone) }
        }
        if dropped { focusActiveBrowser() }
        return dropped
    }

    // MARK: - 다른 창과 주고받기

    /// 다른 창으로 옮기려고 탭과 그 탐색 화면을 뗀다(탐색 화면은 아직 만들지 않았으면 nil).
    /// 창의 마지막 탭이면 `wasLastTab`이 true이고, 이 창은 다시 그리지 않으며 호출 측이 `closeAfterTransfer`로 닫아야 한다.
    func detachTabForTransfer(_ tabID: UUID) -> (tab: PaneTab, browser: BrowserViewController?, wasLastTab: Bool)? {
        guard let tab = layout.tab(id: tabID) else { return nil }
        if layout.tabCount == 1 {
            isEmptiedByTransfer = true
            return (tab, paneArea.takeBrowser(forTab: tabID), true)
        }
        let browser = paneArea.takeBrowser(forTab: tabID)
        guard case .detached = update({ $0.detachTabForTransfer(tabID) }) else { return nil }
        return (tab, browser, false)
    }

    /// 다른 창에서 온 탭을 받을 수 있는지(칸이 있고 같은 id의 탭이 없다).
    func canReceiveTab(_ tabID: UUID, at target: TabDropTarget) -> Bool {
        layout.pane(id: target.paneID) != nil && layout.tab(id: tabID) == nil
    }

    /// 다른 창에서 뗀 탭과 탐색 화면을 `target`에 넣는다. 탭이 들어간 칸이 활성이 되고 포커스를 받는다.
    /// 먼저 `canReceiveTab`으로 확인해야 한다(실패하면 탭을 잃는다).
    @discardableResult
    func receiveTab(_ tab: PaneTab, browser: BrowserViewController?, at target: TabDropTarget) -> Bool {
        guard canReceiveTab(tab.id, at: target) else { return false }
        if let browser { adoptBrowser(browser, forTab: tab.id) }
        let received = update { layout -> Bool in
            switch target {
            case .tabBar(let paneID, let index): return layout.insertTab(tab, intoPane: paneID, at: index)
            case .content(let paneID, let zone): return layout.insertTab(tab, onPane: paneID, zone: zone) != nil
            }
        }
        focusActiveBrowser()
        return received
    }

    /// 마지막 탭을 다른 창으로 옮긴 창을 닫는다. 곧바로 화면에서 내리고, 닫기는 끌기 처리가 끝난 뒤에 한다
    /// (이 창의 탭 뷰가 아직 끌기의 출발점일 수 있다).
    func closeAfterTransfer() {
        isEmptiedByTransfer = true
        window?.orderOut(nil)
        DispatchQueue.main.async { [self] in
            window?.close()
        }
    }

    // MARK: - 떼어 낸 창의 위치

    /// 창을 옮겨 탭 위의 `grabOffset`(탭 왼쪽 위 기준) 자리가 화면 좌표 `screenPoint` 아래에 오게 한다.
    /// 그 점이 있는 화면의 보이는 영역 안으로 맞춘다.
    func moveWindow(placingTab tabID: UUID, grabOffset: NSPoint, under screenPoint: NSPoint) {
        guard let window else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        let anchor: NSPoint
        if let item = paneArea.tabItemView(forTab: tabID), item.window === window {
            let rect = item.convert(item.bounds, to: nil)
            anchor = NSPoint(
                x: rect.minX + min(max(grabOffset.x, 0), rect.width),
                y: rect.maxY - min(max(grabOffset.y, 0), rect.height)
            )
        } else {
            anchor = NSPoint(x: splitController.sidebarWidth + 60, y: window.frame.height - TabBarView.height / 2)
        }
        let screen = NSScreen.screens.first { $0.frame.contains(screenPoint) } ?? window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let frame = TearOffPlacement.frame(
            width: Double(window.frame.width), height: Double(window.frame.height),
            cursorX: Double(screenPoint.x), cursorY: Double(screenPoint.y),
            anchorX: Double(anchor.x), anchorY: Double(anchor.y),
            visible: WindowFrame(visible)
        )
        window.setFrameOrigin(NSPoint(x: frame.x, y: frame.y))
    }
}

extension WindowFrame {
    init(_ rect: NSRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}
