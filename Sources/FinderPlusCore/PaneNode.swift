import Foundation

/// 분할 노드. 같은 방향으로 놓인 자식 2개 이상과, 자식마다 크기 비율을 가진다.
public struct PaneSplit: Identifiable, Equatable, Sendable {
    /// 자식 하나가 가질 수 있는 최소 비율. 칸이 0이 되지 않게 한다.
    /// 자식이 많아 `minimumFraction * 개수 > 1`이면 `1 / 개수`로 낮춘다.
    public static let minimumFraction = 0.05

    public let id: UUID
    public let axis: SplitAxis
    /// 앞(왼쪽·위)에서 뒤(오른쪽·아래) 순서. `PaneLayout` 안에서는 항상 2개 이상이다.
    public internal(set) var children: [PaneNode]
    /// `children`과 개수가 같고 합이 1이다.
    public internal(set) var fractions: [Double]

    /// 트리를 직접 만들 때 쓴다. 비율이 nil이거나 맞지 않으면 `PaneLayout`이 고친다.
    public init(id: UUID = UUID(), axis: SplitAxis, children: [PaneNode], fractions: [Double]? = nil) {
        self.id = id
        self.axis = axis
        self.children = children
        self.fractions = fractions ?? PaneFractions.equal(count: children.count)
    }

    public func index(ofChild nodeID: UUID) -> Int? {
        children.firstIndex { $0.id == nodeID }
    }
}

/// 분할 트리의 노드: 칸(잎) 또는 분할.
public enum PaneNode: Identifiable, Equatable, Sendable {
    case pane(Pane)
    case split(PaneSplit)

    public var id: UUID {
        switch self {
        case .pane(let pane): return pane.id
        case .split(let split): return split.id
        }
    }

    public var pane: Pane? {
        if case .pane(let pane) = self { return pane }
        return nil
    }

    public var split: PaneSplit? {
        if case .split(let split) = self { return split }
        return nil
    }

    /// 이 노드 아래의 칸들. 깊이 우선, 자식 순서대로(왼쪽→오른쪽, 위→아래).
    public var panes: [Pane] {
        switch self {
        case .pane(let pane): return [pane]
        case .split(let split): return split.children.flatMap(\.panes)
        }
    }

    // MARK: - 찾기

    func findNode(_ id: UUID) -> PaneNode? {
        if self.id == id { return self }
        guard case .split(let split) = self else { return nil }
        for child in split.children {
            if let found = child.findNode(id) { return found }
        }
        return nil
    }

    func findPane(containingTab tabID: UUID) -> Pane? {
        switch self {
        case .pane(let pane):
            return pane.containsTab(tabID) ? pane : nil
        case .split(let split):
            for child in split.children {
                if let found = child.findPane(containingTab: tabID) { return found }
            }
            return nil
        }
    }

    func parentSplit(of id: UUID) -> PaneSplit? {
        guard case .split(let split) = self else { return nil }
        if split.children.contains(where: { $0.id == id }) { return split }
        for child in split.children {
            if let found = child.parentSplit(of: id) { return found }
        }
        return nil
    }

    // MARK: - 바꾸기

    /// id가 맞는 칸에 `body`를 적용한다. 찾지 못하면 nil.
    @discardableResult
    mutating func modifyPane<T>(_ id: UUID, _ body: (inout Pane) -> T) -> T? {
        switch self {
        case .pane(var pane):
            guard pane.id == id else { return nil }
            let result = body(&pane)
            self = .pane(pane)
            return result
        case .split(var split):
            for index in split.children.indices {
                if let result = split.children[index].modifyPane(id, body) {
                    self = .split(split)
                    return result
                }
            }
            return nil
        }
    }

    /// id가 맞는 분할에 `body`를 적용한다. 찾지 못하면 nil.
    @discardableResult
    mutating func modifySplit<T>(_ id: UUID, _ body: (inout PaneSplit) -> T) -> T? {
        guard case .split(var split) = self else { return nil }
        if split.id == id {
            let result = body(&split)
            self = .split(split)
            return result
        }
        for index in split.children.indices {
            if let result = split.children[index].modifySplit(id, body) {
                self = .split(split)
                return result
            }
        }
        return nil
    }

    /// id가 맞는 노드를 `transform`의 결과로 바꾼다.
    @discardableResult
    mutating func replaceNode(_ id: UUID, _ transform: (PaneNode) -> PaneNode) -> Bool {
        if self.id == id {
            self = transform(self)
            return true
        }
        guard case .split(var split) = self else { return false }
        for index in split.children.indices where split.children[index].replaceNode(id, transform) {
            self = .split(split)
            return true
        }
        return false
    }

    mutating func forEachPane(_ body: (inout Pane) -> Void) {
        switch self {
        case .pane(var pane):
            body(&pane)
            self = .pane(pane)
        case .split(var split):
            for index in split.children.indices {
                split.children[index].forEachPane(body)
            }
            self = .split(split)
        }
    }
}
