import Foundation

/// 뒤로/앞으로 이동 이력.
public struct NavigationHistory {
    public private(set) var current: URL
    private var backStack: [URL] = []
    private var forwardStack: [URL] = []

    public init(start: URL) {
        current = start
    }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    public enum Direction { case back, forward }

    /// 목록은 단추를 우클릭했을 때만 만들고, 현재 위치에 가까운 순서로 돌려준다.
    public func destinations(_ direction: Direction, limit: Int = 20) -> [URL] {
        let stack = direction == .back ? backStack : forwardStack
        return Array(stack.suffix(max(0, limit)).reversed())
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
        backStack.append(current)
        forwardStack.removeAll()
        current = url
    }

    @discardableResult
    public mutating func goBack() -> URL? {
        guard let previous = backStack.popLast() else { return nil }
        forwardStack.append(current)
        current = previous
        return previous
    }

    @discardableResult
    public mutating func goForward() -> URL? {
        guard let next = forwardStack.popLast() else { return nil }
        backStack.append(current)
        current = next
        return next
    }
}
