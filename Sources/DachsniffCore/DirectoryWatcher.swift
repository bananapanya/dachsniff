import Foundation
import os

/// 폴더 하나의 바로 아래 항목이 바뀌면 알린다. 열린 폴더를 실시간으로 다시 읽는 데 쓴다.
///
/// - 만들고 버리는 비용이 작다. 감시자들은 FSEvents 스트림을 나눠 쓴다.
/// - 만든 순간부터의 변경을 알린다. 실제 감시는 백그라운드에서 이어서 시작하므로 만드는 쪽은 디스크를 기다리지 않는다.
/// - 짧은 시간에 몰린 변경은 `coalescingInterval` 동안 모아 한 번만 알린다.
/// - `cancel()` 하거나 해제되면 더 알리지 않는다(전달 큐에서 부른 경우 보장).
public final class DirectoryWatcher {
    /// 모아 둔 변경 내용.
    public struct Change: Equatable {
        /// 바뀐 바로 아래 항목 이름. 디스크에 저장된 형태(NFD일 수 있음)다.
        public var changedNames: Set<String> = []
        /// 폴더 자체가 옮겨지거나 지워졌거나, 이벤트가 합쳐져 폴더 전체를 다시 읽어야 한다.
        public var directoryChanged = false

        public init(changedNames: Set<String> = [], directoryChanged: Bool = false) {
            self.changedNames = changedNames
            self.directoryChanged = directoryChanged
        }

        public mutating func merge(_ other: Change) {
            changedNames.formUnion(other.changedNames)
            directoryChanged = directoryChanged || other.directoryChanged
        }
    }

    public let directory: URL
    public let coalescingInterval: TimeInterval
    private let queue: DispatchQueue
    private let onChange: (Change) -> Void
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    private struct State {
        var pending: Change?
        var cancelled = false
        var registration: (center: DirectoryWatchCenter, token: Int)?
    }

    /// 바로 감시를 시작한다. `onChange`는 `queue`(기본 메인)에서 불린다.
    public init(
        directory: URL,
        coalescingInterval: TimeInterval = 0.1,
        queue: DispatchQueue = .main,
        onChange: @escaping (Change) -> Void
    ) {
        self.directory = directory
        self.coalescingInterval = coalescingInterval
        self.queue = queue
        self.onChange = onChange
        let eventID = FileEventStream.currentEventID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // FSEvents가 보고하는 형태의 경로로 등록한다.
            let path = CanonicalPath.resolve(directory.path)
            self?.register(path, since: eventID)
        }
    }

    deinit {
        cancel()
    }

    public func cancel() {
        let registration = state.withLockUnchecked { state in
            state.cancelled = true
            state.pending = nil
            defer { state.registration = nil }
            return state.registration
        }
        if let registration { registration.center.unregister(registration.token) }
    }

    private func register(_ path: String, since eventID: UInt64) {
        let center = DirectoryWatchCenter.center(forPath: path)
        let token = center.register(path: path, since: eventID) { [weak self] change in
            self?.receive(change)
        }
        let isCancelled = state.withLockUnchecked { state in
            if !state.cancelled { state.registration = (center, token) }
            return state.cancelled
        }
        if isCancelled { center.unregister(token) }
    }

    // MARK: - 모으기

    private func receive(_ change: Change) {
        let shouldSchedule: Bool = state.withLock {
            guard !$0.cancelled else { return false }
            if $0.pending == nil {
                $0.pending = change
                return true
            }
            $0.pending?.merge(change)
            return false
        }
        guard shouldSchedule else { return }
        queue.asyncAfter(deadline: .now() + coalescingInterval) { [weak self] in
            self?.flush()
        }
    }

    private func flush() {
        let change: Change? = state.withLock {
            guard !$0.cancelled else { return nil }
            defer { $0.pending = nil }
            return $0.pending
        }
        if let change {
            onChange(change)
        }
    }
}
