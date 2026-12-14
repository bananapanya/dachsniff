/// 최근에 사용한 항목을 남기는 캐시. 조회와 삽입은 평균 상수 시간이고, 비용 초과 시 필요한 만큼만 비운다.
/// 한 스레드에서 쓰거나 호출자가 잠금으로 보호한다.
public final class LRUCache<Key: Hashable, Value> {
    private final class Node {
        let key: Key
        let value: Value
        let cost: Int
        weak var previous: Node?
        var next: Node?

        init(_ key: Key, _ value: Value, _ cost: Int) {
            self.key = key
            self.value = value
            self.cost = cost
        }
    }

    private var entries = [Key: Node]()
    private var first: Node?
    private var last: Node?
    private let countLimit: Int
    private let costLimit: Int
    public private(set) var totalCost = 0
    public var count: Int { entries.count }
    public var mostRecentKey: Key? { last?.key }
    public var keys: [Key] { Array(entries.keys) }

    public init(countLimit: Int, costLimit: Int = .max) {
        self.countLimit = max(0, countLimit)
        self.costLimit = max(0, costLimit)
    }

    deinit { removeAll() }

    /// 일괄 갱신과 상태 검사로 사용 순서가 바뀌지 않게 한다.
    public func peek(_ key: Key) -> Value? { entries[key]?.value }

    public func value(for key: Key) -> Value? {
        guard let node = entries[key] else { return nil }
        if node !== last {
            unlink(node)
            append(node)
        }
        return node.value
    }

    @discardableResult
    public func insert(_ value: Value, for key: Key, cost: Int = 1) -> Value? {
        let old = remove(key)
        guard countLimit > 0, cost >= 0, cost <= costLimit else { return old }
        trim(toCount: countLimit - 1, cost: costLimit - cost)
        let node = Node(key, value, cost)
        entries[key] = node
        totalCost += cost
        append(node)
        return old
    }

    @discardableResult
    public func remove(_ key: Key) -> Value? {
        guard let node = entries.removeValue(forKey: key) else { return nil }
        unlink(node)
        totalCost -= node.cost
        return node.value
    }

    public func trim(toCount count: Int, cost: Int = .max) {
        while let oldest = first, entries.count > count || totalCost > cost {
            remove(oldest.key)
        }
    }

    public func removeAll() {
        // 긴 목록의 노드가 재귀적으로 해제되지 않도록 먼저 연결을 끊는다.
        for node in entries.values { node.next = nil }
        first = nil
        last = nil
        entries.removeAll()
        totalCost = 0
    }

    private func unlink(_ node: Node) {
        if first === node { first = node.next }
        if last === node { last = node.previous }
        node.previous?.next = node.next
        node.next?.previous = node.previous
        node.previous = nil
        node.next = nil
    }

    private func append(_ node: Node) {
        node.previous = last
        last?.next = node
        last = node
        if first == nil { first = node }
    }
}
