import Foundation

/// `closeTab(_:)`의 결과.
public enum TabCloseOutcome: Equatable, Sendable {
    /// 탭만 닫았다. 칸은 남고 이웃 탭이 선택됐다.
    case closedTab(paneID: UUID)
    /// 칸의 마지막 탭이라 칸도 닫았다(`closePane`과 같은 규칙). UI는 이 칸의 뷰를 없앤다.
    case closedPane(paneID: UUID)
    /// 마지막 칸의 마지막 탭이라 아무것도 바꾸지 않았다. UI는 창을 닫는다.
    case refusedLastTab
    case notFound
}

/// `moveTab(_:toPane:at:)`의 결과.
public enum TabMoveOutcome: Equatable, Sendable {
    /// 옮겼다. 원래 칸이 비어 닫혔으면 그 칸 id.
    case moved(closedPaneID: UUID?)
    case notFound
}

extension PaneLayout {
    // MARK: - 추가·닫기

    /// 칸(기본은 활성 칸)의 선택된 탭 바로 뒤에 탭을 넣는다. `selecting`이 false면 뒤에서 연다.
    /// 새 탭 id를 돌려주고, 칸을 찾지 못하면 nil.
    @discardableResult
    public mutating func addTab(url: URL, toPane paneID: UUID? = nil, selecting: Bool = true) -> UUID? {
        let tab = PaneTab(url: url)
        let added: Void? = root.modifyPane(paneID ?? activePaneID) { pane in
            pane.insertAfterSelection(tab, select: selecting)
        }
        return added == nil ? nil : tab.id
    }

    /// 탭을 닫는다. 선택된 탭이었으면 오른쪽 이웃, 없으면 왼쪽 이웃이 선택된다.
    /// 칸의 마지막 탭이면 칸을 닫고(`closedPane`), 그것이 마지막 칸이면 거절한다(`refusedLastTab`).
    @discardableResult
    public mutating func closeTab(_ tabID: UUID) -> TabCloseOutcome {
        guard let pane = pane(containingTab: tabID), let index = pane.index(ofTab: tabID) else {
            return .notFound
        }
        if pane.tabs.count == 1 {
            return closePane(pane.id) == .closed ? .closedPane(paneID: pane.id) : .refusedLastTab
        }
        root.modifyPane(pane.id) { $0.removeTab(at: index) }
        return .closedTab(paneID: pane.id)
    }

    // MARK: - 선택

    /// 탭을 그 칸에서 선택한다. 활성 칸은 바꾸지 않는다. 탭이 없으면 false.
    @discardableResult
    public mutating func selectTab(_ tabID: UUID) -> Bool {
        guard let pane = pane(containingTab: tabID), let index = pane.index(ofTab: tabID) else { return false }
        root.modifyPane(pane.id) { $0.selectTab(at: index) }
        return true
    }

    /// 활성 칸에서 다음 탭을 선택한다. 끝에서는 처음으로 돈다. 탭이 하나뿐이면 false.
    @discardableResult
    public mutating func selectNextTab() -> Bool {
        selectTab(offset: 1)
    }

    /// 활성 칸에서 이전 탭을 선택한다. 처음에서는 끝으로 돈다. 탭이 하나뿐이면 false.
    @discardableResult
    public mutating func selectPreviousTab() -> Bool {
        selectTab(offset: -1)
    }

    private mutating func selectTab(offset: Int) -> Bool {
        let count = activePane.tabs.count
        guard count > 1 else { return false }
        root.modifyPane(activePane.id) { pane in
            pane.selectTab(at: ((pane.selectedIndex + offset) % count + count) % count)
        }
        return true
    }

    // MARK: - 옮기기

    /// 탭을 `paneID` 칸의 `index` 위치로 옮긴다.
    ///
    /// - 같은 칸: 순서만 바꾼다. `index`는 옮긴 뒤의 최종 위치이고 범위 밖이면 끝으로 맞춘다. 선택은 유지된다.
    /// - 다른 칸: `index`(0...탭 수, 범위 밖이면 맞춤)에 넣고 그 칸에서 선택한다.
    ///   원래 칸에서는 이웃 탭이 선택되고, 원래 칸이 비면 닫는다. 닫힌 칸이 활성이었으면 도착 칸이 활성이 된다.
    ///   그 밖에는 활성 칸을 바꾸지 않는다.
    @discardableResult
    public mutating func moveTab(_ tabID: UUID, toPane paneID: UUID, at index: Int) -> TabMoveOutcome {
        guard let source = pane(containingTab: tabID),
              let sourceIndex = source.index(ofTab: tabID),
              pane(id: paneID) != nil
        else { return .notFound }

        if source.id == paneID {
            root.modifyPane(paneID) { $0.moveTab(from: sourceIndex, to: index) }
            return .moved(closedPaneID: nil)
        }

        let wasActive = activePaneID == source.id
        let tab = source.tabs[sourceIndex]
        root.modifyPane(paneID) { $0.insert(tab, at: index, select: true) }
        let closed = detachTab(at: sourceIndex, fromPane: source.id).closedPane
        if closed && wasActive { activePaneID = paneID }
        return .moved(closedPaneID: closed ? source.id : nil)
    }

    // MARK: - 탐색

    /// 사용자가 다른 폴더로 이동했을 때 탭의 폴더를 바꾼다. 탭이 없으면 false.
    @discardableResult
    public mutating func updateTabURL(_ tabID: UUID, to url: URL) -> Bool {
        guard let pane = pane(containingTab: tabID), let index = pane.index(ofTab: tabID) else { return false }
        root.modifyPane(pane.id) { $0.tabs[index].url = url }
        return true
    }

    // MARK: - 내부

    /// 칸에서 탭을 뗀다. 칸이 비면 `closePane`으로 닫는다.
    /// 호출 측은 칸과 인덱스가 유효하고, 이 칸이 유일한 칸이 아님을 보장해야 한다.
    mutating func detachTab(at index: Int, fromPane paneID: UUID) -> (tab: PaneTab, closedPane: Bool) {
        guard let tab = root.modifyPane(paneID, { $0.removeTab(at: index) }) else {
            preconditionFailure("detachTab: 칸을 찾을 수 없음")
        }
        guard pane(id: paneID)?.tabs.isEmpty == true else { return (tab, false) }
        closePane(paneID)
        return (tab, true)
    }
}
