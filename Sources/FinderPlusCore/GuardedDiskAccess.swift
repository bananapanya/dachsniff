import Foundation
import os

/// 멈출 수 있는 디스크 호출(개인정보 보호 동의를 기다리는 `open`/`lstat` 등)을 시간 제한을 두고 부른다.
///
/// 호출은 다른 스레드에서 돌고, 부른 쪽은 `timeout`까지만 기다린다. 넘으면 nil을 받고 그 경로(`blockKey`)를
/// 막힌 폴더 목록에 넣는다. 멈춘 호출은 끊을 수 없으므로 그 스레드는 남지만, 결국 돌아오면 목록에서 빼고
/// `onUnblocked`로 알린다(그 폴더를 다시 읽으라는 뜻). 갱신 큐가 멈춰 `stop()`과 실시간 반영이 막히는 일을 막는다.
final class GuardedDiskAccess {
    var timeout: TimeInterval
    let blocked: BlockedDirectorySet
    /// 막혔던 호출이 마침내 돌아왔다. 아무 스레드에서나 불린다.
    var onUnblocked: ((String) -> Void)?
    private let queue = DispatchQueue(label: "FinderPlus.GuardedDiskAccess", qos: .userInitiated, attributes: .concurrent)

    init(timeout: TimeInterval = 2, blocked: BlockedDirectorySet) {
        self.timeout = timeout
        self.blocked = blocked
    }

    private final class Pending<Value>: @unchecked Sendable {
        enum State { case running, done(Value), abandoned }
        let state = OSAllocatedUnfairLock<State>(uncheckedState: .running)
        let finished = DispatchSemaphore(value: 0)
    }

    /// `body`의 결과. 시간 안에 안 끝나면 nil(막힘).
    func run<Value>(blockKey: String, _ body: @escaping () -> Value) -> Value? {
        let pending = Pending<Value>()
        queue.async { [weak self] in
            let value = body()
            let wasAbandoned: Bool = pending.state.withLockUnchecked { state in
                if case .abandoned = state { return true }
                state = .done(value)
                return false
            }
            pending.finished.signal()
            if wasAbandoned, let self {
                self.blocked.remove(blockKey)
                self.onUnblocked?(blockKey)
            }
        }
        if pending.finished.wait(timeout: .now() + timeout) == .success {
            return pending.state.withLockUnchecked { state in
                if case .done(let value) = state { return value }
                return nil
            }
        }
        return pending.state.withLockUnchecked { state -> Value? in
            if case .done(let value) = state { return value }
            state = .abandoned
            blocked.insert(blockKey)
            return nil
        }
    }
}
