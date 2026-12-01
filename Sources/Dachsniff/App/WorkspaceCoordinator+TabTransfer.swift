import AppKit
import DachsniffCore

// MARK: - 창 사이 탭 옮기기, 새 창으로 떼어 내기
//
// - 다른 창의 탭 막대·내용 영역에 놓으면 그 창으로 옮긴다. 원래 창의 마지막 탭이었으면 원래 창을 닫는다.
// - 받는 곳 없이 탐색 창 밖에 놓으면 그 탭만 가진 새 창을 만든다(원래 창 크기, 탭이 커서 아래).
//   창의 탭이 하나뿐이면 새 창 대신 그 창을 옮긴다. 탐색 창 안의 받지 않는 곳에 놓으면 아무 일도 없다.
// - 어느 경우든 탐색 화면(이력·선택·스크롤 위치·보기 방식)을 그대로 넘긴다. 저장은 양쪽 창의 `onStateChange`가 예약한다.

extension WorkspaceCoordinator: TabTransferRouting, TabDragHandling {
    /// 탭을 가진 창.
    func controller(containingTab tabID: UUID) -> BrowserWindowController? {
        controllers.first { !$0.isEmptiedByTransfer && $0.layout.tab(id: tabID) != nil }
    }

    // MARK: - TabTransferRouting

    func canTransferTab(_ tabID: UUID, to destination: BrowserWindowController) -> Bool {
        guard let source = controller(containingTab: tabID) else { return false }
        return source !== destination
    }

    func transferTab(_ tabID: UUID, to destination: BrowserWindowController, at target: TabDropTarget) -> Bool {
        guard let source = controller(containingTab: tabID), source !== destination,
              destination.canReceiveTab(tabID, at: target),
              let detached = source.detachTabForTransfer(tabID)
        else { return false }
        let received = destination.receiveTab(detached.tab, browser: detached.browser, at: target)
        if detached.wasLastTab { retire(source) }
        bringToFront(destination)
        scheduleSave()
        return received
    }

    func moveTabToNewWindow(_ tabID: UUID, from source: BrowserWindowController) {
        guard let controller = detachIntoNewWindow(tabID, from: source), let window = controller.window,
              let sourceWindow = source.window else { return }
        window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: sourceWindow.frame.minX, y: sourceWindow.frame.maxY)))
        bringToFront(controller)
    }

    // MARK: - TabDragHandling

    func isOverBrowserWindow(_ screenPoint: NSPoint) -> Bool {
        controllers.contains { controller in
            guard let window = controller.window, window.isVisible, !window.isMiniaturized else { return false }
            return window.frame.contains(screenPoint)
        }
    }

    func tabDragEndedOutside(_ tabID: UUID, at screenPoint: NSPoint, grabOffset: NSPoint) {
        tearOffTab(tabID, at: screenPoint, grabOffset: grabOffset)
    }

    /// 탭 끌기가 받는 곳 없이 `screenPoint`에서 끝났을 때. 탐색 창 위면 아무것도 하지 않고 nil.
    /// 아니면 탭을 새 창으로 떼어 내고(창의 탭이 하나뿐이면 그 창을 옮기고) 그 창을 돌려준다.
    /// `grabOffset`(탭 왼쪽 위 기준)의 자리가 커서 아래에 오게 놓는다.
    @discardableResult
    func tearOffTab(_ tabID: UUID, at screenPoint: NSPoint, grabOffset: NSPoint) -> BrowserWindowController? {
        guard !isOverBrowserWindow(screenPoint), let source = controller(containingTab: tabID) else { return nil }
        if source.layout.tabCount == 1 {
            source.moveWindow(placingTab: tabID, grabOffset: grabOffset, under: screenPoint)
            bringToFront(source)
            return source
        }
        guard let controller = detachIntoNewWindow(tabID, from: source) else { return nil }
        controller.moveWindow(placingTab: tabID, grabOffset: grabOffset, under: screenPoint)
        bringToFront(controller)
        return controller
    }

    // MARK: - 내부

    /// 탭을 원래 창에서 떼어 그 탭만 가진 새 창을 만든다(아직 띄우지 않는다). 크기·사이드바는 원래 창을 따른다.
    /// 원래 창의 탭이 하나뿐이면 nil(창을 하나 더 만들 이유가 없다).
    private func detachIntoNewWindow(_ tabID: UUID, from source: BrowserWindowController) -> BrowserWindowController? {
        guard source.layout.tabCount > 1 else { return nil }
        let sourceState = source.state
        guard let detached = source.detachTabForTransfer(tabID) else { return nil }
        let state = WindowState(
            layout: PaneLayout(tab: detached.tab),
            sidebarWidth: sourceState.sidebarWidth,
            isSidebarVisible: sourceState.isSidebarVisible,
            frame: sourceState.frame
        )
        let controller = makeController(state, browsers: detached.browser.map { [detached.tab.id: $0] } ?? [:])
        scheduleSave()
        return controller
    }

    /// 마지막 탭을 내준 창을 닫는다. 닫히기 전에도 저장 대상(`currentState`)과 탭 찾기에서는 이미 빠져 있다.
    private func retire(_ controller: BrowserWindowController) {
        controller.closeAfterTransfer()
    }
}
