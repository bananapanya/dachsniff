import CoreServices
import Foundation
import os

/// `FSEventStream`을 감싼다. 파일 단위 이벤트를 묶음으로 지정한 큐에 전달한다.
///
/// 계약:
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
    private let queue: DispatchQueue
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
        self.queue = queue
        sink = EventSink(handler: onEvents)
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
        FSEventStreamSetDispatchQueue(created, queue)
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

    /// 쌓인 이벤트를 지금 전달 큐로 보내고 그 처리가 끝날 때까지 기다린다. 전달 큐에서 부르지 않는다.
    public func flushSync() {
        guard let stream else { return }
        FSEventStreamFlushSync(stream)
    }

    /// 이 스트림이 마지막으로 본 이벤트 ID. 시작 전이면 nil.
    public var latestEventID: UInt64? {
        guard let stream else { return nil }
        return FSEventStreamGetLatestEventId(stream)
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
final class EventSink {
    private let handler: ([FileEvent]) -> Void
    private let active = OSAllocatedUnfairLock(initialState: false)

    init(handler: @escaping ([FileEvent]) -> Void) {
        self.handler = handler
    }

    func setActive(_ value: Bool) {
        active.withLock { $0 = value }
    }

    func deliver(_ events: [FileEvent]) {
        guard active.withLock({ $0 }), !events.isEmpty else { return }
        handler(events)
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
    sink.deliver(events)
}
