import Foundation

/// 병렬 순회용 작업 더미. 작업이 비었고 처리 중인 작업자도 없으면 끝난다.
/// 깊이 우선(LIFO)이라 대기 목록이 폴더 깊이 정도로만 자란다.
final class TraversalQueue<Item> {
    private let condition = NSCondition()
    private var items: [Item]
    private var active = 0
    private var stopped = false

    init(_ initial: [Item]) {
        items = initial
    }

    /// 다음 작업. 모두 끝났거나 멈췄으면 nil. 받은 작업은 끝나면 `finishOne()`을 불러야 한다.
    func next() -> Item? {
        condition.lock()
        defer { condition.unlock() }
        while items.isEmpty && active > 0 && !stopped {
            condition.wait()
        }
        guard !stopped, let item = items.popLast() else {
            condition.broadcast()
            return nil
        }
        active += 1
        return item
    }

    func push(_ newItems: [Item]) {
        guard !newItems.isEmpty else { return }
        condition.lock()
        items.append(contentsOf: newItems)
        condition.broadcast()
        condition.unlock()
    }

    func finishOne() {
        condition.lock()
        active -= 1
        if active == 0 && items.isEmpty { condition.broadcast() }
        condition.unlock()
    }

    func stop() {
        condition.lock()
        stopped = true
        items.removeAll()
        condition.broadcast()
        condition.unlock()
    }
}
