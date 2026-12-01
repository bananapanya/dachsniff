import Foundation

/// `closePane(_:)`의 결과.
public enum PaneCloseOutcome: Equatable, Sendable {
    /// 칸을 닫았다. 새 활성 칸은 `activePaneID`로 읽는다.
    case closed
    /// 남은 칸이 하나뿐이라 닫지 않았다. 레이아웃은 그대로다.
    case refusedLastPane
    case notFound
}

extension PaneLayout {
    // MARK: - 분할

    /// 칸을 나눠 `url` 탭 하나를 가진 새 칸을 만든다. 새 칸 id를 돌려주고, 칸을 찾지 못하면 nil.
    ///
    /// 부모 분할이 같은 방향이면 새 칸을 형제로 넣고 원래 칸의 비율을 둘이 반씩 나눈다.
    /// 아니면 원래 칸 자리를 자식 둘(0.5, 0.5)짜리 새 분할로 바꾼다.
    @discardableResult
    public mutating func splitPane(
        _ paneID: UUID,
        axis: SplitAxis,
        placement: PanePlacement = .after,
        url: URL,
        activate: Bool = true
    ) -> UUID? {
        guard pane(id: paneID) != nil else { return nil }
        let newPane = Pane(url: url)
        insert(newPane, beside: paneID, axis: axis, placement: placement)
        if activate { activePaneID = newPane.id }
        return newPane.id
    }

    /// 탭을 원래 칸에서 떼어 `paneID` 옆의 새 칸으로 옮긴다(탭을 칸 가장자리로 끌어 놓을 때).
    /// 새 칸은 활성이 된다. 원래 칸이 비면 닫는다.
    /// 칸이나 탭을 찾지 못했거나, 탭이 `paneID`의 유일한 탭이면 아무것도 바꾸지 않고 nil.
    @discardableResult
    public mutating func splitPane(
        _ paneID: UUID,
        axis: SplitAxis,
        placement: PanePlacement = .after,
        movingTab tabID: UUID
    ) -> UUID? {
        guard pane(id: paneID) != nil,
              let source = pane(containingTab: tabID),
              let index = source.index(ofTab: tabID),
              !(source.id == paneID && source.tabs.count == 1)
        else { return nil }

        let tab = detachTab(at: index, fromPane: source.id).tab
        let newPane = Pane(tab: tab)
        insert(newPane, beside: paneID, axis: axis, placement: placement)
        activePaneID = newPane.id
        return newPane.id
    }

    /// 다른 창에서 온 탭(같은 id)으로 `paneID` 옆에 새 칸을 만든다. 새 칸은 활성이 된다.
    /// 칸이 없거나 같은 id의 탭이 이미 이 레이아웃에 있으면 아무것도 바꾸지 않고 nil.
    @discardableResult
    public mutating func splitPane(
        _ paneID: UUID,
        axis: SplitAxis,
        placement: PanePlacement = .after,
        insertingTab tab: PaneTab
    ) -> UUID? {
        guard pane(id: paneID) != nil, self.tab(id: tab.id) == nil else { return nil }
        let newPane = Pane(tab: tab)
        insert(newPane, beside: paneID, axis: axis, placement: placement)
        activePaneID = newPane.id
        return newPane.id
    }

    private mutating func insert(_ newPane: Pane, beside paneID: UUID, axis: SplitAxis, placement: PanePlacement) {
        if let parent = parentSplit(of: paneID), parent.axis == axis {
            root.modifySplit(parent.id) { split in
                guard let index = split.index(ofChild: paneID) else { return }
                let half = split.fractions[index] / 2
                let target = placement == .before ? index : index + 1
                split.fractions[index] = half
                split.children.insert(.pane(newPane), at: target)
                split.fractions.insert(half, at: target)
            }
        } else {
            root.replaceNode(paneID) { original in
                let children: [PaneNode] = placement == .before
                    ? [.pane(newPane), original]
                    : [original, .pane(newPane)]
                return .split(PaneSplit(axis: axis, children: children, fractions: [0.5, 0.5]))
            }
        }
        repairTree()
    }

    // MARK: - 닫기

    /// 칸을 닫는다. 남은 형제들이 닫힌 칸의 비율을 원래 비율대로 나눠 갖는다.
    /// 자식이 하나 남은 분할은 부모로 접히고, 그 결과 같은 방향 분할이 겹치면 펼친다.
    ///
    /// 닫힌 칸이 활성이었으면 그 자리에 가장 가까운 칸이 활성이 된다:
    /// 앞(왼쪽·위) 형제가 있으면 그 안의 마지막 칸, 없으면 뒤 형제 안의 첫 칸.
    @discardableResult
    public mutating func closePane(_ paneID: UUID) -> PaneCloseOutcome {
        guard pane(id: paneID) != nil else { return .notFound }
        guard let parent = parentSplit(of: paneID), let index = parent.index(ofChild: paneID) else {
            return .refusedLastPane
        }

        let neighbour = index > 0
            ? parent.children[index - 1].panes.last
            : parent.children[index + 1].panes.first
        root.modifySplit(parent.id) { split in
            split.children.remove(at: index)
            split.fractions.remove(at: index)
        }
        if activePaneID == paneID, let neighbour {
            activePaneID = neighbour.id
        }
        repairTree()
        return .closed
    }

    // MARK: - 크기

    /// 분할의 비율을 바꾼다(구분선을 끌었을 때). 합 1로 맞추고 각 값을 최소값 이상으로 올린다.
    /// UI는 적용 뒤의 `split(id:)?.fractions`로 다시 배치해야 한다(clamp로 값이 바뀔 수 있다).
    /// 분할이 없거나 개수가 맞지 않으면 false.
    @discardableResult
    public mutating func setFractions(_ fractions: [Double], forSplit splitID: UUID) -> Bool {
        guard let split = split(id: splitID), split.children.count == fractions.count else { return false }
        root.modifySplit(splitID) { split in
            split.fractions = PaneFractions.normalized(fractions, count: split.children.count)
        }
        return true
    }

    /// 분할의 자식들을 같은 크기로 맞춘다. 분할이 없으면 false.
    @discardableResult
    public mutating func equalizeFractions(forSplit splitID: UUID) -> Bool {
        root.modifySplit(splitID) { split in
            split.fractions = PaneFractions.equal(count: split.children.count)
        } != nil
    }

    // MARK: - 활성 칸

    /// 칸이 없으면 false.
    @discardableResult
    public mutating func activatePane(_ paneID: UUID) -> Bool {
        guard pane(id: paneID) != nil else { return false }
        activePaneID = paneID
        return true
    }

    /// 시각 순서로 다음 칸을 활성으로 한다. 끝에서는 처음으로 돈다. 새 활성 칸 id를 돌려준다.
    @discardableResult
    public mutating func activateNextPane() -> UUID {
        activatePane(offset: 1)
    }

    /// 시각 순서로 이전 칸을 활성으로 한다. 처음에서는 끝으로 돈다. 새 활성 칸 id를 돌려준다.
    @discardableResult
    public mutating func activatePreviousPane() -> UUID {
        activatePane(offset: -1)
    }

    private mutating func activatePane(offset: Int) -> UUID {
        let ids = panes.map(\.id)
        let current = ids.firstIndex(of: activePaneID) ?? 0
        let next = ((current + offset) % ids.count + ids.count) % ids.count
        activePaneID = ids[next]
        return activePaneID
    }
}
