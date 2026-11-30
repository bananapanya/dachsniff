import Foundation

/// 분할 트리의 불변식을 다시 세운다. 바꾸는 연산 뒤와 디코딩 뒤에 한 번씩 돈다.
///
/// - 탭이 없는 칸은 버린다.
/// - 자식이 없는 분할은 버리고, 자식이 하나인 분할은 그 자식으로 바꾼다.
/// - 같은 방향의 분할이 겹치면 펼친다(안쪽 비율에 바깥 비율을 곱해 부모에 넣는다).
/// - 비율은 개수를 맞추고 합 1로 맞춘 뒤 최소값으로 clamp한다. 버린 자식의 몫은 남은 자식이 비율대로 나눈다.
/// - 겹치는 id(칸·분할·탭)는 뒤에 나온 쪽에 새 id를 준다.
enum PaneTreeRepair {
    static func repaired(_ node: PaneNode, seen: inout Set<UUID>) -> PaneNode? {
        switch node {
        case .pane(let pane):
            return repairedPane(pane, seen: &seen).map(PaneNode.pane)
        case .split(let split):
            return repairedSplit(split, seen: &seen)
        }
    }

    private static func repairedPane(_ pane: Pane, seen: inout Set<UUID>) -> Pane? {
        let tabs = pane.tabs.map { tab -> PaneTab in
            let id = unique(tab.id, seen: &seen)
            return id == tab.id ? tab : PaneTab(id: id, url: tab.url)
        }
        return Pane(id: unique(pane.id, seen: &seen), tabs: tabs, selectedIndex: pane.selectedIndex)
    }

    private static func repairedSplit(_ split: PaneSplit, seen: inout Set<UUID>) -> PaneNode? {
        let id = unique(split.id, seen: &seen)
        let fractions = PaneFractions.normalized(split.fractions, count: split.children.count, minimum: 0)
        var children: [PaneNode] = []
        var weights: [Double] = []

        for (child, weight) in zip(split.children, fractions) {
            guard let fixed = repaired(child, seen: &seen) else { continue }
            if case .split(let inner) = fixed, inner.axis == split.axis {
                children.append(contentsOf: inner.children)
                weights.append(contentsOf: inner.fractions.map { $0 * weight })
            } else {
                children.append(fixed)
                weights.append(weight)
            }
        }

        switch children.count {
        case 0: return nil
        case 1: return children[0]
        default:
            return .split(PaneSplit(
                id: id,
                axis: split.axis,
                children: children,
                fractions: PaneFractions.normalized(weights, count: children.count)
            ))
        }
    }

    private static func unique(_ id: UUID, seen: inout Set<UUID>) -> UUID {
        if seen.insert(id).inserted { return id }
        let fresh = UUID()
        seen.insert(fresh)
        return fresh
    }
}
