import Foundation

/// 병렬 순회용 작업 더미. 작업이 비었고 처리 중인 작업이 없으면 끝난다.
/// 깊이 우선(LIFO)이라 대기 목록이 폴더 깊이 정도로만 자란다.
///
/// 작업자는 받은 작업을 바로 끝내지 않고 모았다가(쓰기 잠금을 덜 잡으려고) 한꺼번에 `finish(_:)`할 수 있다.
/// 그래서 모은 작업이 있는 작업자는 `next(holding: true)`로 묻는다. 더미가 비었으면 기다리지 않고
/// `.flushFirst`를 받아 모은 것을 먼저 내보낸다(그래야 다른 작업자가 그 하위 폴더를 받을 수 있다).
final class TraversalQueue<Item> {
    enum Next {
        case item(Item)
        /// 더미가 비었다. 모아 둔 작업을 먼저 끝내라.
        case flushFirst
        /// 모두 끝났거나 멈췄다.
        case done
    }

    private let condition = NSCondition()
    private var items: [Item]
    private var active = 0
    private var stopped = false

    init(_ initial: [Item]) {
        items = initial
    }

    /// 다음 작업. 받은 작업은 끝나면 `finish(_:)`로 알려야 한다.
    func next(holding: Bool = false) -> Next {
        condition.lock()
        defer { condition.unlock() }
        while items.isEmpty && active > 0 && !stopped && !holding {
            condition.wait()
        }
        if stopped { return .done }
        if let item = items.popLast() {
            active += 1
            return .item(item)
        }
        if holding { return .flushFirst }
        condition.broadcast()
        return .done
    }

    func push(_ newItems: [Item]) {
        guard !newItems.isEmpty else { return }
        condition.lock()
        items.append(contentsOf: newItems)
        condition.broadcast()
        condition.unlock()
    }

    /// 받은 작업 `count`개가 끝났다(하위 작업은 그 전에 `push`해 둔다).
    func finish(_ count: Int = 1) {
        guard count > 0 else { return }
        condition.lock()
        active -= count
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

    var isStopped: Bool {
        condition.lock()
        defer { condition.unlock() }
        return stopped
    }

    /// 끝났거나 멈출 때까지 최대 `timeout`초 기다린다. 끝났으면(멈췄으면) true.
    func waitUntilDone(timeout: TimeInterval) -> Bool {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date().addingTimeInterval(timeout)
        while !(stopped || (items.isEmpty && active == 0)) {
            if !condition.wait(until: deadline) { break }
        }
        return stopped || (items.isEmpty && active == 0)
    }
}
