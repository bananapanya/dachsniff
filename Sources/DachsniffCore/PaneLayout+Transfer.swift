import Foundation

/// `detachTabForTransfer(_:)`의 결과.
public enum TabTransferOutcome: Equatable, Sendable {
    /// 탭을 뗐다. 칸이 비어 닫혔으면 그 칸 id.
    case detached(PaneTab, closedPaneID: UUID?)
    /// 창의 하나뿐인 탭이다. 빈 레이아웃은 없으므로 레이아웃은 그대로 두고, 호출 측이 이 레이아웃의 창을 닫아야 한다.
    case lastTab(PaneTab)
    case notFound
}

// 탭을 다른 창으로 옮기기(끌어 놓기, 새 창으로 떼어 내기). 탭 id는 그대로 간다.
// UI는 같은 id로 탐색 화면을 넘겨 이력·선택·스크롤 위치를 지킨다.

extension PaneLayout {
    /// 이미 있는 탭 하나짜리 칸 하나로 시작한다(떼어 낸 탭의 새 창).
    public init(tab: PaneTab) {
        let pane = Pane(tab: tab)
        root = .pane(pane)
        activePaneID = pane.id
    }

    /// 모든 칸의 탭 수.
    public var tabCount: Int {
        panes.reduce(0) { $0 + $1.tabs.count }
    }

    /// 다른 창으로 옮기려고 탭을 뗀다. 칸이 비면 닫는다(`closePane`과 같은 규칙으로 활성 칸이 옮겨 간다).
    /// 창의 하나뿐인 탭이면 레이아웃을 바꾸지 않고 `.lastTab`을 돌려준다.
    public mutating func detachTabForTransfer(_ tabID: UUID) -> TabTransferOutcome {
        guard let source = pane(containingTab: tabID), let index = source.index(ofTab: tabID) else { return .notFound }
        let tab = source.tabs[index]
        if tabCount == 1 { return .lastTab(tab) }
        let closed = detachTab(at: index, fromPane: source.id).closedPane
        return .detached(tab, closedPaneID: closed ? source.id : nil)
    }

    /// 다른 창에서 온 탭을 칸의 `index`(0...탭 수, 범위 밖이면 맞춤)에 넣고 선택한다. 그 칸이 활성이 된다.
    /// 칸이 없거나 같은 id의 탭이 이미 있으면 false.
    @discardableResult
    public mutating func insertTab(_ tab: PaneTab, intoPane paneID: UUID, at index: Int) -> Bool {
        guard self.tab(id: tab.id) == nil, pane(id: paneID) != nil else { return false }
        root.modifyPane(paneID) { $0.insert(tab, at: index, select: true) }
        activatePane(paneID)
        return true
    }

    /// 다른 창에서 온 탭을 칸의 내용 영역에 놓는다. 가장자리면 그쪽의 새 칸, 가운데면 그 칸의 끝.
    /// 탭이 들어간 칸 id를 돌려주고 그 칸이 활성이 된다. 칸이 없거나 같은 id의 탭이 이미 있으면 nil.
    @discardableResult
    public mutating func insertTab(_ tab: PaneTab, onPane paneID: UUID, zone: PaneDropZone) -> UUID? {
        guard let target = pane(id: paneID) else { return nil }
        if let split = zone.split {
            return splitPane(paneID, axis: split.axis, placement: split.placement, insertingTab: tab)
        }
        return insertTab(tab, intoPane: paneID, at: target.tabs.count) ? paneID : nil
    }
}
