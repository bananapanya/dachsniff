import Foundation
import os

/// 열쇠(보통 경로)마다 값을 백그라운드에서 읽어 두는 캐시.
///
/// 멈출 수 있는 읽기(개인정보 보호 동의를 기다리는 폴더의 표시 이름·아이콘, 응답 없는 네트워크 볼륨)를
/// 메인 스레드에서 하지 않으려고 쓴다. 부르는 쪽은 `value(for:)`가 nil이면 자리 표시를 그리고 `request`한다.
///
/// - 열쇠마다 읽기는 많아야 하나만 돈다. 읽는 중(멈춘 것 포함)인 열쇠의 요청은 무시하므로
///   돌아오지 않는 읽기가 있어도 일과 스레드가 쌓이지 않는다.
/// - 읽은 값은 끝나자마자 캐시에 들어간다(메인 스레드를 거치지 않는다). 값이 처음 생기거나 바뀌었으면
///   `onChange`를 `deliverQueue`에서 부른다.
/// - 값이 `countLimit`개를 넘으면 캐시를 비운다(읽는 중인 것은 그대로 둔다). 다시 필요하면 다시 읽는다.
/// - 스레드 안전하다. `onChange`는 쓰기 전에 한 번 정한다.
public final class BackgroundValueCache<Key: Hashable, Value: Equatable>: @unchecked Sendable {
    /// 값이 처음 생기거나 바뀐 열쇠. `deliverQueue`에서 불린다.
    public var onChange: ((Key) -> Void)?

    private struct State {
        var values: [Key: Value] = [:]
        /// 읽는 중인 열쇠와, 그 읽기가 끝나면 떠나는 묶음(`wait`용).
        var inFlight: [Key: DispatchGroup] = [:]
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let resolve: (Key) -> Value
    private let workQueue: DispatchQueue
    private let deliverQueue: DispatchQueue
    private let countLimit: Int

    /// - Parameters:
    ///   - workQueue: 읽기를 돌릴 큐. 동시 큐면 멈춘 열쇠 하나가 다른 열쇠를 막지 않지만 멈춘 열쇠마다 스레드를 하나씩 잡는다.
    ///     직렬 큐면 스레드는 하나지만 멈춘 읽기 뒤의 요청이 모두 기다린다.
    public init(
        workQueue: DispatchQueue = DispatchQueue(label: "Dachsniff.BackgroundValueCache", qos: .userInitiated, attributes: .concurrent),
        deliverQueue: DispatchQueue = .main,
        countLimit: Int = .max,
        resolve: @escaping (Key) -> Value
    ) {
        self.workQueue = workQueue
        self.deliverQueue = deliverQueue
        self.countLimit = max(1, countLimit)
        self.resolve = resolve
    }

    /// 캐시된 값. 아직 읽지 않았으면 nil.
    public func value(for key: Key) -> Value? {
        state.withLockUnchecked { $0.values[key] }
    }

    /// 읽는 중인지(멈춘 읽기 포함).
    public func isPending(_ key: Key) -> Bool {
        state.withLockUnchecked { $0.inFlight[key] != nil }
    }

    /// 캐시에 없으면 읽기 시작한다. 이번에 읽기를 시작했으면 true.
    @discardableResult
    public func request(_ key: Key) -> Bool {
        start(key, evenIfCached: false)
    }

    /// 캐시에 있어도 다시 읽는다(폴더가 사라졌거나 이름이 바뀌었을 수 있을 때). 옛 값은 새 값이 올 때까지 남는다.
    /// 이미 읽는 중이면 아무것도 하지 않는다. 이번에 읽기를 시작했으면 true.
    @discardableResult
    public func refresh(_ key: Key) -> Bool {
        start(key, evenIfCached: true)
    }

    /// `keys` 중 읽는 중인 것이 끝날 때까지 기다린다. 다 끝났으면 true, `timeout`을 넘기면 false.
    /// 완료 시 변경 알림은 큐에 등록돼 있다. 알림이 실행될 때까지 기다리지는 않는다.
    /// 부른 스레드를 막는다. 스냅샷처럼 결과를 꼭 반영해야 하는 곳에서만 짧게 쓴다.
    @discardableResult
    public func wait<S: Sequence>(for keys: S, timeout: TimeInterval) -> Bool where S.Element == Key {
        let deadline = DispatchTime.now() + timeout
        let groups = state.withLockUnchecked { state in keys.compactMap { state.inFlight[$0] } }
        return groups.allSatisfy { $0.wait(timeout: deadline) == .success }
    }

    private func start(_ key: Key, evenIfCached: Bool) -> Bool {
        let group: DispatchGroup? = state.withLockUnchecked { state in
            guard state.inFlight[key] == nil, evenIfCached || state.values[key] == nil else { return nil }
            let group = DispatchGroup()
            group.enter()
            state.inFlight[key] = group
            return group
        }
        guard let group else { return false }
        workQueue.async { [self] in
            let value = resolve(key)
            state.withLockUnchecked { state in
                if state.values[key] == nil, state.values.count >= countLimit {
                    state.values.removeAll(keepingCapacity: true)
                }
                let old = state.values.updateValue(value, forKey: key)
                // wait가 완료를 관측하기 전에 알림을 예약해야 뒤따르는 화면 갱신이 알림을 앞지르지 않는다.
                if old != value {
                    deliverQueue.async { [self] in onChange?(key) }
                }
                state.inFlight[key] = nil
            }
            group.leave()
        }
        return true
    }
}
