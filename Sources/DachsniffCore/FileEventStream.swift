import CoreServices
import Foundation
import os

/// `FSEventStream`을 감싼다. 파일 단위 이벤트를 묶음으로 지정한 큐에 전달한다.
///
/// 계약:
/// - 전달 큐가 바쁘면 그동안 온 이벤트를 모아 두었다가 한 묶음으로 전달한다.
/// - `start()` 이후 `stop()` 전까지만 `onEvents`가 불린다. 전달 큐에서 `stop()`을 부르면 그 뒤로는
///   절대 불리지 않는다. 다른 스레드에서 부르면 이미 실행 중인 콜백 하나는 끝까지 돈다.
/// - 해제되면 스스로 멈춘다. 콜백은 스트림을 강하게 잡지 않는다.
/// - 경로는 심볼릭 링크가 풀린 실제 경로로 온다(`/var` → `/private/var`).
public final class FileEventStream {
    public struct Options {
        /// 이벤트를 모아 전달하는 지연(초).
        public var latency: TimeInterval = 0.3
        /// 이 ID 이후의 과거 이벤트부터 재생한다. nil이면 지금부터.
        public var sinceEventID: UInt64?
        /// 이 프로세스가 만든 변경은 받지 않는다.
        public var ignoreSelf = false
        /// 감시 경로 자체가 옮겨지거나 지워지면 `rootChanged`를 받는다.
        public var watchRoot = true
        /// 조용하던 뒤의 첫 이벤트를 지연 없이 보낸다.
        public var noDefer = false

        public init(
            latency: TimeInterval = 0.3,
            sinceEventID: UInt64? = nil,
            ignoreSelf: Bool = false,
            watchRoot: Bool = true,
            noDefer: Bool = false
        ) {
            self.latency = latency
            self.sinceEventID = sinceEventID
            self.ignoreSelf = ignoreSelf
            self.watchRoot = watchRoot
            self.noDefer = noDefer
        }
    }

    public let paths: [String]
    public let options: Options
    /// FSEvents 콜백을 받는 큐. 전달 큐가 바빠도 막히지 않게 따로 둔다.
    private let receivingQueue = DispatchQueue(label: "Dachsniff.FileEvents", qos: .userInitiated)
    private let sink: EventSink
    private var stream: FSEventStreamRef?

    public init(
        paths: [String],
        options: Options = Options(),
        queue: DispatchQueue,
        onEvents: @escaping ([FileEvent]) -> Void
    ) {
        self.paths = paths
        self.options = options
        sink = EventSink(paths: paths, queue: queue, handler: onEvents)
    }

    deinit {
        stop()
    }

    public var isRunning: Bool { stream != nil }

    /// 스트림을 만들고 시작한다. 이미 돌고 있으면 true. 경로가 없거나 시스템이 거부하면 false.
    @discardableResult
    public func start() -> Bool {
        if stream != nil { return true }
        guard !paths.isEmpty else { return false }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(sink).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<EventSink>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<EventSink>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            fileEventStreamCallback,
            &context,
            paths as CFArray,
            options.sinceEventID ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            options.latency,
            createFlags
        ) else { return false }

        sink.setActive(true)
        FSEventStreamSetDispatchQueue(created, receivingQueue)
        guard FSEventStreamStart(created) else {
            sink.setActive(false)
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        return true
    }

    /// 멈추고 해제한다. 여러 번 불러도 된다.
    public func stop() {
        sink.setActive(false)
        guard let stream else { return }
        self.stream = nil
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    /// 시스템 전체의 현재 이벤트 ID.
    public static var currentEventID: UInt64 {
        FSEventsGetCurrentEventId()
    }

    /// 장치의 FSEvents 데이터베이스 UUID. 바뀌면 그 장치에 대해 저장해 둔 이벤트 ID는 무효다.
    public static func eventDatabaseUUID(forDevice device: dev_t) -> String? {
        guard let uuid = FSEventsCopyUUIDForDevice(device) else { return nil }
        return CFUUIDCreateString(kCFAllocatorDefault, uuid) as String?
    }

    /// 경로가 있는 장치의 FSEvents 데이터베이스 UUID.
    public static func eventDatabaseUUID(forPath path: String) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return eventDatabaseUUID(forDevice: info.st_dev)
    }

    private var createFlags: FSEventStreamCreateFlags {
        var flags = kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagUseExtendedData
        if options.ignoreSelf { flags |= kFSEventStreamCreateFlagIgnoreSelf }
        if options.watchRoot { flags |= kFSEventStreamCreateFlagWatchRoot }
        if options.noDefer { flags |= kFSEventStreamCreateFlagNoDefer }
        return FSEventStreamCreateFlags(flags)
    }
}

// MARK: - 콜백

/// 스트림의 컨텍스트. 스트림이 따로 잡고 있으므로 `FileEventStream`보다 오래 살 수 있다.
///
/// 콜백에서는 받아 두기만 하고 전달 큐로 넘긴다. 콜백이 30초쯤 막히면 이벤트가 몇백 개뿐이어도 FSEvents가 그것을 버리고
/// 감시 경로 전체를 다시 훑으라고 알린다(실측). 다시 훑는 동안 또 막히면 끝없이 되풀이된다.
final class EventSink {
    private struct State {
        var isActive = false
        var waiting: [FileEvent] = []
    }

    private let paths: [String]
    private let queue: DispatchQueue
    private let limit: Int
    private let handler: ([FileEvent]) -> Void
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// - Parameter limit: 이보다 많이 모이면(약 100MB) 낱낱의 변경을 버리고 감시 경로를 다시 훑게 한다.
    init(paths: [String], queue: DispatchQueue, limit: Int = 500_000, handler: @escaping ([FileEvent]) -> Void) {
        self.paths = paths
        self.queue = queue
        self.limit = limit
        self.handler = handler
    }

    func setActive(_ value: Bool) {
        state.withLock { $0 = State(isActive: value) }
    }

    /// 콜백에서 부른다.
    func receive(_ events: [FileEvent]) {
        let isFirst = state.withLock { state -> Bool in
            guard state.isActive, !events.isEmpty else { return false }
            let isFirst = state.waiting.isEmpty
            state.waiting += events
            if state.waiting.count > limit { state.waiting = Self.collapsed(state.waiting, paths: paths) }
            return isFirst
        }
        if isFirst { queue.async { self.deliver() } }
    }

    private func deliver() {
        let events = state.withLock { state -> [FileEvent] in
            defer { state.waiting = [] }
            return state.waiting
        }
        if !events.isEmpty { handler(events) }
    }

    /// 항목의 변경만 다시 훑기 하나로 바꾼다. FSEvents가 넘쳤을 때 보내는 것과 같다.
    private static func collapsed(_ events: [FileEvent], paths: [String]) -> [FileEvent] {
        let last = events.reduce(0) { max($0, $1.id) }
        return events.filter { !$0.flags.isDisjoint(with: .streamNotices) }
            + paths.map { FileEvent(path: $0, flags: [.mustScanSubDirs, .userDropped], id: last) }
    }
}

private func fileEventStreamCallback(
    _ stream: ConstFSEventStreamRef,
    _ info: UnsafeMutableRawPointer?,
    _ count: Int,
    _ eventPaths: UnsafeMutableRawPointer,
    _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIDs: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    let sink = Unmanaged<EventSink>.fromOpaque(info).takeUnretainedValue()
    // UseCFTypes + UseExtendedData: CFArray of CFDictionary { "path": CFString, "fileID": CFNumber }.
    let items = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as NSArray
    var events: [FileEvent] = []
    events.reserveCapacity(count)
    for index in 0..<min(count, items.count) {
        let item = items[index]
        let path: String
        var inode: UInt64?
        if let dictionary = item as? NSDictionary {
            path = dictionary["path"] as? String ?? ""
            inode = (dictionary["fileID"] as? NSNumber)?.uint64Value
        } else {
            path = item as? String ?? ""
        }
        events.append(FileEvent(
            path: path,
            flags: FileEventFlags(rawValue: eventFlags[index]),
            id: eventIDs[index],
            inode: inode
        ))
    }
    sink.receive(events)
}
