import Foundation

/// 창 하나의 칸 배치: N분할 트리와 활성 칸.
///
/// 불변식(모든 공개 연산 뒤에 성립한다):
/// - 칸은 1개 이상이고, 칸마다 탭이 1개 이상이다.
/// - 분할은 자식이 2개 이상이고, 같은 방향의 분할이 바로 안에 겹치지 않는다.
/// - 비율은 자식 수와 같고 합이 1이며, 각 값은 `PaneSplit.minimumFraction` 이상이다.
/// - `activePaneID`는 항상 트리 안의 칸을 가리킨다.
/// - 칸·분할·탭의 id는 서로 겹치지 않고, 연산을 거쳐도 유지된다(UI가 뷰 컨트롤러를 살려 둘 수 있게).
///   예외: 분할이 접히거나 펼쳐지면 그 분할 노드는 사라진다.
///
/// 활성 칸은 `activatePane`, 다음/이전 칸 이동, 분할(`activate` 인자), 칸 닫기에서만 바뀐다.
/// 탭 선택·추가는 활성 칸을 바꾸지 않는다. 필요하면 UI가 `activatePane`을 함께 부른다.
public struct PaneLayout: Equatable, Sendable {
    public internal(set) var root: PaneNode
    public internal(set) var activePaneID: UUID

    /// 탭 하나짜리 칸 하나로 시작한다.
    public init(url: URL) {
        let pane = Pane(url: url)
        root = .pane(pane)
        activePaneID = pane.id
    }

    /// 주어진 트리를 고쳐서 쓴다(`PaneTreeRepair` 참고). 남는 칸이 없으면 nil.
    /// `activePaneID`가 없거나 트리에 없으면 시각 순서의 첫 칸을 활성으로 한다.
    public init?(root: PaneNode, activePaneID: UUID?) {
        var seen = Set<UUID>()
        guard let fixed = PaneTreeRepair.repaired(root, seen: &seen), let first = fixed.panes.first else {
            return nil
        }
        self.root = fixed
        if let activePaneID, fixed.findNode(activePaneID)?.pane != nil {
            self.activePaneID = activePaneID
        } else {
            self.activePaneID = first.id
        }
    }

    // MARK: - 조회

    /// 시각 순서(깊이 우선, 각 분할의 앞→뒤)의 칸들. 다음/이전 칸 이동도 이 순서를 따른다.
    public var panes: [Pane] { root.panes }

    public var paneCount: Int { panes.count }

    /// 창 오른쪽 위에 닿는 칸. 활성 칸과 무관하게 좌우 분할에서는 마지막, 위아래에서는 첫 자식을 따른다.
    public var topRightPaneID: UUID {
        var node = root
        while case .split(let split) = node {
            node = split.children[split.axis == .sideBySide ? split.children.count - 1 : 0]
        }
        return node.id
    }

    public var activePane: Pane {
        pane(id: activePaneID) ?? panes[0]
    }

    public var activeTab: PaneTab { activePane.selectedTab }

    public func pane(id: UUID) -> Pane? {
        root.findNode(id)?.pane
    }

    public func split(id: UUID) -> PaneSplit? {
        root.findNode(id)?.split
    }

    public func node(id: UUID) -> PaneNode? {
        root.findNode(id)
    }

    /// 노드(칸 또는 분할)를 직접 담은 분할. 루트이거나 없으면 nil.
    public func parentSplit(of nodeID: UUID) -> PaneSplit? {
        root.parentSplit(of: nodeID)
    }

    public func pane(containingTab tabID: UUID) -> Pane? {
        root.findPane(containingTab: tabID)
    }

    public func tab(id: UUID) -> PaneTab? {
        guard let pane = pane(containingTab: id), let index = pane.index(ofTab: id) else { return nil }
        return pane.tabs[index]
    }

    // MARK: - 내부

    /// 구조를 바꾼 뒤 불변식을 다시 세운다. 활성 칸이 사라졌으면 첫 칸으로 옮긴다.
    mutating func repairTree() {
        var seen = Set<UUID>()
        if let fixed = PaneTreeRepair.repaired(root, seen: &seen) {
            root = fixed
        }
        if pane(id: activePaneID) == nil, let first = panes.first {
            activePaneID = first.id
        }
    }
}
