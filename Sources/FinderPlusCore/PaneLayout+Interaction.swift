import Foundation

// 창 UI의 명령(탭 끌어 놓기, ⌘1–⌘9, 크기 균등하게)을 모델 연산으로 옮긴다.
// UI 없이 테스트할 수 있게 여기에 둔다.

extension PaneLayout {
    // MARK: - 탭 끌어 놓기

    /// 탭 막대에 탭을 놓았을 때. `insertionIndex`는 놓은 자리의 탭 사이 위치(0...탭 수)이며,
    /// 끌고 있는 탭도 아직 그 칸에 있는 상태로 센다(같은 칸이면 뺀 뒤의 최종 위치로 바꾼다).
    ///
    /// 놓은 탭은 도착 칸에서 선택되고, 도착 칸이 활성이 된다. 원래 칸이 비면 닫힌다.
    @discardableResult
    public mutating func dropTab(_ tabID: UUID, onPane paneID: UUID, insertionIndex: Int) -> TabMoveOutcome {
        guard let source = pane(containingTab: tabID),
              let sourceIndex = source.index(ofTab: tabID),
              pane(id: paneID) != nil
        else { return .notFound }

        var target = insertionIndex
        if source.id == paneID, insertionIndex > sourceIndex {
            target -= 1
        }
        let outcome = moveTab(tabID, toPane: paneID, at: target)
        selectTab(tabID)
        activatePane(paneID)
        return outcome
    }

    // MARK: - 번호로 탭 고르기

    /// ⌘1–⌘9가 가리키는 활성 칸의 탭. 1–8은 그 순서의 탭, 9는 마지막 탭(Safari와 같다).
    /// 해당하는 탭이 없으면 nil.
    public func tab(forShortcutNumber number: Int) -> PaneTab? {
        let tabs = activePane.tabs
        switch number {
        case 9: return tabs.last
        case 1...8: return tabs.indices.contains(number - 1) ? tabs[number - 1] : nil
        default: return nil
        }
    }

    // MARK: - 크기

    /// 분할이 하나라도 있는지(크기 균등하게 메뉴를 켤지).
    public var hasSplits: Bool { root.split != nil }

    /// 모든 분할의 자식을 같은 크기로 맞춘다. 분할이 없으면 false.
    @discardableResult
    public mutating func equalizeAllFractions() -> Bool {
        let ids = Self.splitIDs(in: root)
        for id in ids {
            equalizeFractions(forSplit: id)
        }
        return !ids.isEmpty
    }

    private static func splitIDs(in node: PaneNode) -> [UUID] {
        guard case .split(let split) = node else { return [] }
        return [split.id] + split.children.flatMap(splitIDs(in:))
    }
}
