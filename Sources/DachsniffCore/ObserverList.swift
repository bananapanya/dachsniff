import Foundation

/// 변경 알림 구독 하나. 이 객체를 들고 있는 동안만 알림을 받는다.
/// `cancel()`을 부르거나 해제되면 구독이 끝난다. 들고 있는 동안만 이어지는 다른 것(색인 잠깐 쓰기)에도 쓴다.
public final class Observation {
    private var cancelHandler: (() -> Void)?

    public init(cancel: @escaping () -> Void) {
        cancelHandler = cancel
    }

    public func cancel() {
        cancelHandler?()
        cancelHandler = nil
    }

    deinit {
        cancel()
    }
}

/// 여러 구독자에게 같은 값을 알린다. 창이 여러 개여도 저장소 하나를 같이 쓸 수 있게 한다.
/// 스레드 안전하지 않다. 소유자와 같은 스레드(보통 메인 스레드)에서만 쓴다.
public final class ObserverList<Value> {
    private var handlers: [UUID: (Value) -> Void] = [:]
    /// 등록 순서대로 알리기 위한 순서.
    private var order: [UUID] = []

    public init() {}

    public var isEmpty: Bool { handlers.isEmpty }

    public func add(_ handler: @escaping (Value) -> Void) -> Observation {
        let id = UUID()
        handlers[id] = handler
        order.append(id)
        return Observation { [weak self] in
            self?.handlers[id] = nil
            self?.order.removeAll { $0 == id }
        }
    }

    public func notify(_ value: Value) {
        // 알림 중에 구독이 바뀌어도 안전하도록 사본을 돈다.
        for id in order {
            handlers[id]?(value)
        }
    }
}
