import Foundation

/// 뒤로/앞으로 이동 이력.
public struct NavigationHistory {
    /// 탭을 떠나지 않는 짧은 이력만 보관한다. 파일 목록이나 대량 선택을 붙잡아 두지 않는다.
    public struct Position: Equatable {
        public static let selectionLimit = 256
        public let mode: ViewMode
        public let horizontal: Double
        public let vertical: Double
        public let selection: [URL]
        /// 폴더의 내용은 붙잡지 않고, 복귀 때 열 경로만 보관한다.
        public static let expansionLimit = 64
        public let expandedFolders: [URL]

        public init(
            mode: ViewMode, horizontal: Double, vertical: Double, selection: [URL], expandedFolders: [URL] = []
        ) {
            self.mode = mode
            self.horizontal = horizontal
            self.vertical = vertical
            // 일부만 선택해 복원하면 사용자가 전체를 대상으로 착각할 수 있다.
            self.selection = selection.count <= Self.selectionLimit ? selection : []
            self.expandedFolders = mode == .list ? Array(expandedFolders.prefix(Self.expansionLimit)) : []
        }
    }

    private struct Visit {
        let url: URL
        var position: Position?
    }

    private var active: Visit
    private var backStack: [Visit] = []
    private var forwardStack: [Visit] = []

    public var current: URL { active.url }
    public var position: Position? {
        get { active.position }
        set { active.position = newValue }
    }

    public init(start: URL) {
        active = Visit(url: start)
    }

    private static func push(_ visit: Visit, onto stack: inout [Visit]) {
        stack.append(visit)
        // 방문 경로는 그대로 두고 각 방향으로 가까운 20곳의 위치만 유지한다.
        if stack.count > 20 { stack[stack.count - 21].position = nil }
    }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    public enum Direction { case back, forward }

    /// 목록은 단추를 우클릭했을 때만 만들고, 현재 위치에 가까운 순서로 돌려준다.
    public func destinations(_ direction: Direction, limit: Int = 20) -> [URL] {
        let stack = direction == .back ? backStack : forwardStack
        return stack.suffix(max(0, limit)).reversed().map(\.url)
    }

    /// 같은 경로를 여러 번 방문했더라도 고른 순서까지 정확히 이동한다.
    @discardableResult
    public mutating func jump(_ direction: Direction, steps: Int) -> URL? {
        let available = direction == .back ? backStack.count : forwardStack.count
        guard steps > 0, steps <= available else { return nil }
        for _ in 0..<steps {
            if direction == .back { goBack() } else { goForward() }
        }
        return current
    }

    /// 새 위치로 이동한다. 앞으로 이력은 버린다.
    public mutating func visit(_ url: URL) {
        guard url != current else { return }
        Self.push(active, onto: &backStack)
        forwardStack.removeAll()
        active = Visit(url: url)
    }

    @discardableResult
    public mutating func goBack() -> URL? {
        guard let previous = backStack.popLast() else { return nil }
        Self.push(active, onto: &forwardStack)
        active = previous
        return previous.url
    }

    @discardableResult
    public mutating func goForward() -> URL? {
        guard let next = forwardStack.popLast() else { return nil }
        Self.push(active, onto: &backStack)
        active = next
        return next.url
    }
}
