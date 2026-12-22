import Foundation
import os

/// 볼륨 루트 하나의 색인(훑기) 한 번. 자기 `IndexBuilder`로 엔진의 작업 큐 밖에서 돈다.
final class VolumeRootScan {
    let path: String
    let builder: IndexBuilder
    /// 훑기를 시작할 때의 시스템 이벤트 ID. 이보다 앞선 이 루트 아래 이벤트는 훑기가 디스크를 직접 읽어 이미 반영한다.
    let startEventID: UInt64
    /// 훑기를 돌리는 스레드가 끝나면 빠진다.
    private let driver = DispatchGroup()

    /// 훑는 동안 이 루트 아래에서 온 이벤트(경로별로 합침). 훑기가 끝난 뒤 다시 적용한다.
    /// 읽어 둔 목록을 넣기 전에 온 삭제를 놓치지 않기 위해서다. 작업 큐에서만 쓴다.
    var deferredEvents: [String: FileEvent] = [:]
    /// 미룬 이벤트가 너무 많아 버렸다. 끝나면 루트를 통째로 다시 훑는다. 작업 큐에서만 쓴다.
    var deferredOverflowed = false

    static let deferredEventLimit = 20_000

    init(path: String, builder: IndexBuilder, startEventID: UInt64) {
        self.path = path
        self.builder = builder
        self.startEventID = startEventID
        driver.enter()
    }

    func driverFinished() {
        driver.leave()
    }

    /// 훑기 스레드와 작업자 스레드가 모두 끝날 때까지 `deadline`까지 기다린다.
    func waitUntilStopped(deadline: Date) -> Bool {
        guard driver.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success else { return false }
        return builder.waitForWorkers(timeout: max(0, deadline.timeIntervalSinceNow))
    }

    var isStopped: Bool { waitUntilStopped(deadline: Date()) }

    /// 작업 큐에서 부른다.
    func deferEvent(_ event: FileEvent) {
        guard !deferredOverflowed else { return }
        let path = CanonicalPath.trimmed(event.path)
        if let previous = deferredEvents[path] {
            deferredEvents[path] = FileEvent(
                path: path, flags: previous.flags.union(event.flags), id: max(previous.id, event.id),
                inode: event.inode ?? previous.inode
            )
        } else {
            deferredEvents[path] = FileEvent(path: path, flags: event.flags, id: event.id, inode: event.inode)
        }
        if deferredEvents.count > Self.deferredEventLimit {
            deferredEvents = [:]
            deferredOverflowed = true
        }
    }
}

/// 엔진의 볼륨 루트 기록. 앱이 바란 목록(요청)과 지금 인덱스에 든 목록(활성), 진행 중인 훑기를 둔다.
/// 스레드 안전하다(`releaseVolumeRoot`가 아무 스레드에서나 훑기를 취소해야 해서 잠금 하나로 지킨다).
final class VolumeRootRegistry {
    private struct State {
        var generation = 0
        /// 앱이 준 경로(끝의 `/`만 뗌).
        var requested: [String] = []
        /// `generation`의 요청을 실제 경로로 정리한 것. 정리가 끝나기 전에는 nil.
        var desired: [String]?
        /// 지금 인덱스에 든 볼륨 루트(훑는 중 포함). 넣은 순서.
        var active: [String] = []
        var scans: [String: VolumeRootScan] = [:]
        /// 취소했거나 끝났지만(늦게 열리는 폴더만 남음) 작업자가 아직 볼륨을 읽고 있을 수 있는 훑기.
        var stopping: [VolumeRootScan] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// 새 요청을 기록하고 그 세대 번호를 돌려준다.
    func request(_ paths: [String]) -> Int {
        state.withLock {
            $0.generation += 1
            $0.requested = paths
            $0.desired = nil
            return $0.generation
        }
    }

    var requested: [String] { state.withLock { $0.requested } }

    /// 앱이 준 경로나 정리한 경로가 `paths`에 든 것을 뺀 요청(앱이 준 경로).
    func requested(excluding paths: Set<String>) -> [String] {
        state.withLock { state in
            let desired = state.desired
            return state.requested.indices.compactMap { position in
                let raw = state.requested[position]
                if paths.contains(raw) { return nil }
                if let desired, desired.count == state.requested.count, paths.contains(desired[position]) { return nil }
                return raw
            }
        }
    }

    /// 정리한 경로를 기록한다. 그 사이 새 요청이 왔으면 버리고 false.
    func resolve(_ paths: [String], generation: Int) -> Bool {
        state.withLock {
            guard $0.generation == generation else { return false }
            $0.desired = paths
            return true
        }
    }

    var desired: [String]? { state.withLock { $0.desired } }

    /// 요청에서 뺀다(앱이 꺼내기 전에 놓아준 루트, 사라진 루트). 다음 `setVolumeRoots`에 다시 들어오면 다시 넣는다.
    func forget(_ path: String) {
        state.withLock { state in
            if let desired = state.desired, desired.count == state.requested.count {
                let keep = desired.indices.filter { desired[$0] != path && state.requested[$0] != path }
                state.requested = keep.map { state.requested[$0] }
                state.desired = keep.map { desired[$0] }
            } else {
                state.requested.removeAll { $0 == path }
            }
        }
    }

    /// 앱이 준 경로나 정리한 경로가 `path`와 같은 활성·요청 루트(정리한 경로).
    func match(_ path: String) -> String? {
        state.withLock { state in
            if state.active.contains(path) || state.desired?.contains(path) == true { return path }
            if let position = state.requested.firstIndex(of: path), let desired = state.desired,
               state.requested.count == desired.count {
                return desired[position]
            }
            return nil
        }
    }

    var active: [String] { state.withLock { $0.active } }

    func activate(_ path: String) {
        state.withLock { if !$0.active.contains(path) { $0.active.append(path) } }
    }

    func deactivate(_ path: String) {
        state.withLock { $0.active.removeAll { $0 == path } }
    }

    func scan(for path: String) -> VolumeRootScan? {
        state.withLock { $0.scans[path] }
    }

    var scans: [VolumeRootScan] { state.withLock { Array($0.scans.values) } }

    /// 훑기를 등록한다. 같은 루트의 앞 훑기는 취소한다.
    func register(_ scan: VolumeRootScan) {
        cancelScan(for: scan.path)
        state.withLock { $0.scans[scan.path] = scan }
    }

    /// 이 훑기가 아직 그 루트의 현재 훑기면 빼고 true. 읽기가 끝날 때까지는 `stoppingScans(for:)`에 남는다.
    func unregister(_ scan: VolumeRootScan) -> Bool {
        let wasCurrent = state.withLock { state -> Bool in
            guard state.scans[scan.path] === scan else { return false }
            state.scans[scan.path] = nil
            state.stopping.append(scan)
            return true
        }
        forgetStoppedScans()
        return wasCurrent
    }

    /// 루트의 훑기를 취소하고 뺀다. 읽기가 끝날 때까지는 `stoppingScans(for:)`에 남는다.
    func cancelScan(for path: String) {
        let scans = state.withLock { state -> [VolumeRootScan] in
            if let scan = state.scans.removeValue(forKey: path) { state.stopping.append(scan) }
            return state.stopping.filter { $0.path == path }
        }
        for scan in scans { scan.builder.cancel() }
        forgetStoppedScans()
    }

    /// 취소했든 끝났든 아직 읽기가 남은 그 루트의 훑기.
    func stoppingScans(for path: String) -> [VolumeRootScan] {
        forgetStoppedScans()
        return state.withLock { $0.stopping.filter { $0.path == path } }
    }

    private func forgetStoppedScans() {
        let stopped = state.withLock { $0.stopping }.filter(\.isStopped)
        guard !stopped.isEmpty else { return }
        state.withLock { $0.stopping.removeAll { scan in stopped.contains { $0 === scan } } }
    }

    /// 모든 훑기를 취소하고 활성 목록을 비운다(엔진이 멈추거나 기본 루트를 다시 색인할 때).
    func cancelAll() {
        let scans = state.withLock { state -> [VolumeRootScan] in
            state.stopping += state.scans.values
            state.scans = [:]
            state.active = []
            return state.stopping
        }
        for scan in scans { scan.builder.cancel() }
    }
}
