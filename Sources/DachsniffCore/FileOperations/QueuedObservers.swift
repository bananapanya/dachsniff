import Foundation

/// 아무 스레드에서나 구독할 수 있고, 알림은 정해진 큐에서 보내는 구독자 목록.
/// `ObserverList`는 한 스레드 전용이라 백그라운드 작업이 알리는 곳에는 이것을 쓴다.
final class QueuedObservers<Value> {
    private let lock = NSLock()
    private var handlers: [(id: UUID, handler: (Value) -> Void)] = []
    private let queue: DispatchQueue

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func add(_ handler: @escaping (Value) -> Void) -> Observation {
        let id = UUID()
        lock.lock()
        handlers.append((id, handler))
        lock.unlock()
        return Observation { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.handlers.removeAll { $0.id == id }
            self.lock.unlock()
        }
    }

    /// 지금 `queue` 위에 있다고 보고 바로 알린다.
    func notifyOnQueue(_ value: Value) {
        lock.lock()
        let current = handlers.map(\.handler)
        lock.unlock()
        for handler in current {
            handler(value)
        }
    }

    func notify(_ value: Value) {
        queue.async { [weak self] in
            self?.notifyOnQueue(value)
        }
    }
}
