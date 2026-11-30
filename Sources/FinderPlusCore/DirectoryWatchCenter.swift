import Foundation

/// 여러 `DirectoryWatcher`가 FSEvents 스트림 하나를 나눠 쓰게 한다.
/// 감시 폴더 집합이 바뀌면 스트림을 새로 만들되, 이전 스트림이 본 마지막 이벤트 ID부터 이어 받아
/// 교체하는 사이의 변경을 놓치지 않는다. 모든 상태는 내부 직렬 큐에서만 바뀐다.
final class DirectoryWatchCenter {
    static let shared = DirectoryWatchCenter()

    typealias Sink = (DirectoryWatcher.Change) -> Void

    private struct Registration {
        let path: String
        let sink: Sink
    }

    private let queue = DispatchQueue(label: "FinderPlus.DirectoryWatchCenter")
    private let latency: TimeInterval
    private var registrations: [Int: Registration] = [:]
    private var nextToken = 0
    private var stream: FileEventStream?
    private var streamPaths: Set<String> = []
    private var restartScheduled = false
    /// 다음 스트림이 이어 받을 이벤트 ID.
    private var resumeEventID: UInt64?

    init(latency: TimeInterval = 0.05) {
        self.latency = latency
    }

    /// `path`는 `CanonicalPath.resolve`로 정리된 경로여야 한다.
    func register(path: String, sink: @escaping Sink) -> Int {
        queue.sync {
            nextToken += 1
            registrations[nextToken] = Registration(path: path, sink: sink)
            if !streamPaths.contains(path) {
                // 등록 시점부터의 변경을 받도록, 아직 이어 받을 ID가 없으면 지금 ID를 잡는다.
                if resumeEventID == nil { resumeEventID = FileEventStream.currentEventID }
                scheduleRestart()
            }
            return nextToken
        }
    }

    func unregister(_ token: Int) {
        queue.async { [self] in
            guard registrations.removeValue(forKey: token) != nil else { return }
            scheduleRestart()
        }
    }

    // MARK: - 스트림 교체

    private func scheduleRestart() {
        guard !restartScheduled else { return }
        restartScheduled = true
        // 탐색 중 연달아 오는 등록·해제를 한 번의 교체로 모은다.
        queue.async { [self] in
            restartScheduled = false
            restartIfNeeded()
        }
    }

    private func restartIfNeeded() {
        let wanted = Set(registrations.values.map(\.path))
        guard wanted != streamPaths else { return }
        if let stream {
            resumeEventID = stream.latestEventID ?? resumeEventID
            stream.stop()
            self.stream = nil
        }
        streamPaths = wanted
        guard !wanted.isEmpty else {
            resumeEventID = nil
            return
        }
        let options = FileEventStream.Options(latency: latency, sinceEventID: resumeEventID, noDefer: true)
        let newStream = FileEventStream(paths: wanted.sorted(), options: options, queue: queue) { [weak self] events in
            self?.dispatch(events)
        }
        if newStream.start() {
            stream = newStream
        } else {
            streamPaths = []
        }
    }

    // MARK: - 이벤트 분배

    private func dispatch(_ events: [FileEvent]) {
        var changes: [String: DirectoryWatcher.Change] = [:]
        for event in events where !event.flags.contains(.historyDone) {
            let path = event.path
            let flags = event.flags
            // 경로 자체가 감시 폴더이거나 그 상위가 다시 훑어야 하는 경우: 폴더 전체를 다시 읽게 한다.
            if flags.contains(.mustScanSubDirs) || flags.contains(.rootChanged)
                || flags.contains(.userDropped) || flags.contains(.kernelDropped) {
                for watched in streamPaths
                where CanonicalPath.isSameOrDescendant(watched, of: path) || path.isEmpty {
                    changes[watched, default: .init()].directoryChanged = true
                }
                continue
            }
            if streamPaths.contains(path), !flags.isDisjoint(with: [.removed, .renamed]) {
                changes[path, default: .init()].directoryChanged = true
            }
            if let parent = CanonicalPath.parent(of: path), streamPaths.contains(parent),
               !flags.isDisjoint(with: .itemChanges) {
                changes[parent, default: .init()].changedNames.insert(CanonicalPath.lastComponent(of: path))
            }
        }
        guard !changes.isEmpty else { return }
        for registration in registrations.values {
            if let change = changes[registration.path] {
                registration.sink(change)
            }
        }
    }
}
