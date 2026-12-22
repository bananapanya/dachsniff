import Foundation
import os

/// 여러 `DirectoryWatcher`가 FSEvents 스트림 몇 개를 나눠 쓰게 한다. 모든 상태는 내부 직렬 큐에서만 바뀐다.
///
/// 스트림에는 폴더를 더할 수 없다. 전체를 새로 만들어 갈아 끼우면 넘겨받는 사이의 변경이 드물게 사라지므로,
/// 새 폴더에는 스트림을 하나 더 만들고 맡은 폴더를 아무도 보지 않게 된 스트림만 멈춘다.
/// 수가 늘면 하나로 모으되 이전 스트림을 잠시 함께 돌린다.
///
/// 등록과 해제는 기다리지 않고 돌아온다. 응답하지 않는 볼륨에서는 스트림을 만들다 오래 멈출 수 있어서다.
/// 같은 까닭으로 네트워크 볼륨은 따로 모은다. 거기서 멈춰도 로컬 폴더의 변경은 계속 온다.
final class DirectoryWatchCenter {
    private static let local = DirectoryWatchCenter()
    private static let network = DirectoryWatchCenter()

    static func center(forPath path: String) -> DirectoryWatchCenter {
        MountTable.current().canCheck(URL(fileURLWithPath: path, isDirectory: true)) ? local : network
    }

    typealias Sink = (DirectoryWatcher.Change) -> Void

    private struct Registration {
        let path: String
        let eventID: UInt64
        let sink: Sink
    }

    /// 스트림 하나와 그 스트림이 맡은 폴더.
    private struct Source {
        let stream: FileEventStream
        /// 이 ID까지의 이벤트는 등록 전의 것이라 알리지 않는다.
        let paths: [String: UInt64]
        /// 폴더마다 마지막으로 지나간 이벤트 ID.
        var seen: [String: UInt64] = [:]
    }

    private let queue = DispatchQueue(label: "Dachsniff.DirectoryWatchCenter")
    private let latency: TimeInterval
    private let sourceLimit: Int
    /// 하나로 모을 때 이전 스트림을 함께 돌리는 시간. 그 앞의 변경은 이전 스트림만 전하는데, 조금 늦게 올 수 있다.
    private let overlap: TimeInterval
    private let lastToken = OSAllocatedUnfairLock(initialState: 0)
    private var registrations: [Int: Registration] = [:]
    private var sources: [Int: Source] = [:]
    private var lastSource = 0
    private var isMerging = false
    private var updateScheduled = false

    init(latency: TimeInterval = 0.05, sourceLimit: Int = 8, overlap: TimeInterval = 2) {
        self.latency = latency
        self.sourceLimit = sourceLimit
        self.overlap = overlap
    }

    /// `eventID` 뒤의 변경을 알린다. `path`는 `CanonicalPath.resolve`로 정리된 경로여야 한다.
    func register(path: String, since eventID: UInt64, sink: @escaping Sink) -> Int {
        let token = lastToken.withLock { token in
            token += 1
            return token
        }
        queue.async { [self] in
            registrations[token] = Registration(path: path, eventID: eventID, sink: sink)
            // 이미 보는 폴더인데 그 사이 지나간 변경이 있으면, 무엇이었는지 모르므로 폴더 전체를 다시 읽게 한다.
            if sources.values.contains(where: { $0.seen[path, default: 0] > eventID }) { sink(.init(directoryChanged: true)) }
            scheduleUpdate()
        }
        return token
    }

    func unregister(_ token: Int) {
        queue.async { [self] in
            guard registrations.removeValue(forKey: token) != nil else { return }
            scheduleUpdate()
        }
    }

    /// 돌고 있는 스트림 수(테스트용).
    var sourceCount: Int { queue.sync { sources.count } }

    // MARK: - 스트림 맞추기

    private func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        // 탐색 중 연달아 오는 등록·해제를 한 번에 처리한다.
        queue.async { [self] in
            updateScheduled = false
            update()
        }
    }

    private func update() {
        let wanted = Dictionary(registrations.values.map { ($0.path, $0.eventID) }, uniquingKeysWith: min)
        for (number, source) in sources where !source.paths.keys.contains(where: { wanted[$0] != nil }) { stop(number) }
        let missing = wanted.filter { path, _ in !sources.values.contains { $0.paths[path] != nil } }
        if let oldest = missing.values.min() { start(missing, since: oldest) }
        if sources.count > sourceLimit { merge(wanted) }
    }

    @discardableResult
    private func start(_ paths: [String: UInt64], since eventID: UInt64) -> Bool {
        lastSource += 1
        let number = lastSource
        let options = FileEventStream.Options(latency: latency, sinceEventID: eventID, noDefer: true)
        let stream = FileEventStream(paths: paths.keys.sorted(), options: options, queue: queue) { [weak self] events in
            self?.dispatch(events, from: number)
        }
        guard stream.start() else { return false }
        sources[number] = Source(stream: stream, paths: paths)
        return true
    }

    private func stop(_ number: Int) {
        sources.removeValue(forKey: number)?.stream.stop()
    }

    private func merge(_ wanted: [String: UInt64]) {
        guard !isMerging else { return }
        let replaced = Array(sources.keys)
        guard start(wanted, since: FileEventStream.currentEventID) else { return }
        isMerging = true
        queue.asyncAfter(deadline: .now() + overlap) { [weak self] in
            guard let self else { return }
            self.isMerging = false
            replaced.forEach(self.stop)
            // 모으는 사이 이전 스트림에 기대어 등록된 폴더가 있으면 새로 맡긴다.
            self.update()
        }
    }

    // MARK: - 이벤트 분배

    private func dispatch(_ events: [FileEvent], from number: Int) {
        guard let paths = sources[number]?.paths else { return }
        var changes: [String: DirectoryWatcher.Change] = [:]
        var seen: [String: UInt64] = [:]
        for event in events where !event.flags.contains(.historyDone) {
            let path = event.path
            let flags = event.flags
            func note(_ watched: String, _ edit: (inout DirectoryWatcher.Change) -> Void) {
                // 감시 폴더가 옮겨졌다는 이벤트에는 ID가 없다(0).
                guard let start = paths[watched], event.id == 0 || event.id > start else { return }
                edit(&changes[watched, default: .init()])
                seen[watched] = max(seen[watched, default: 0], event.id)
            }
            // 경로 자체가 감시 폴더이거나 그 상위가 다시 훑어야 하는 경우: 폴더 전체를 다시 읽게 한다.
            if !flags.isDisjoint(with: [.rescans, .rootChanged]) {
                for watched in paths.keys where CanonicalPath.isSameOrDescendant(watched, of: path) || path.isEmpty {
                    note(watched) { $0.directoryChanged = true }
                }
                continue
            }
            if !flags.isDisjoint(with: [.removed, .renamed]) {
                note(path) { $0.directoryChanged = true }
            }
            if let parent = CanonicalPath.parent(of: path), !flags.isDisjoint(with: .itemChanges) {
                note(parent) { $0.changedNames.insert(CanonicalPath.lastComponent(of: path)) }
            }
        }
        guard !changes.isEmpty else { return }
        sources[number]?.seen.merge(seen, uniquingKeysWith: max)
        for registration in registrations.values {
            if let change = changes[registration.path] {
                registration.sink(change)
            }
        }
    }
}
