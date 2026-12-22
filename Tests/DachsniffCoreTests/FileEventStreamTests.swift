import Foundation
import Testing
@testable import DachsniffCore

/// 전달 큐가 바쁜 동안의 변경. FSEvents는 콜백이 30초쯤 막히면 변경을 버리고 감시 경로 전체를 다시 훑으라고 알린다.
@Suite struct FileEventStreamTests {
    /// 전달 큐에서만 쓴다.
    private final class Log: @unchecked Sendable {
        var deliveries: [[FileEvent]] = []
    }

    private let queue = DispatchQueue(label: "test.file-events")
    private let log = Log()

    private func event(_ path: String, _ flags: FileEventFlags, _ id: UInt64) -> FileEvent {
        FileEvent(path: path, flags: flags, id: id)
    }

    private func makeSink(limit: Int) -> EventSink {
        let sink = EventSink(paths: ["/a", "/b"], queue: queue, limit: limit) { [log] in log.deliveries.append($0) }
        sink.setActive(true)
        return sink
    }

    @Test func changesMadeWhileTheQueueIsBusyArriveTogether() async throws {
        let tree = try TemporaryTree("event-stream")
        let stream = FileEventStream(paths: [tree.path], options: .init(latency: 0.01), queue: queue) { [log] in
            log.deliveries.append($0)
        }
        #expect(stream.start())
        defer { stream.stop() }

        queue.suspend()
        for number in 0..<20 {
            try tree.makeFile("\(number).txt")
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        queue.resume()

        #expect(await eventually { queue.sync { !log.deliveries.isEmpty } })
        let first = Set(queue.sync { log.deliveries.first ?? [] }.map(\.path))
        #expect((0..<10).allSatisfy { first.contains(tree.fullPath("\($0).txt")) })
    }

    @Test func tooManyWaitingChangesBecomeOneRescan() {
        let sink = makeSink(limit: 4)
        queue.suspend()
        sink.receive([event("/a/1", .created, 1), event("/a", .historyDone, 2)])
        sink.receive([event("/a/3", .created, 3), event("/b/4", .created, 4)])
        sink.receive([event("/b/5", .removed, 5)])
        sink.receive([event("/b/6", .created, 6)])
        queue.resume()

        let rescan: FileEventFlags = [.mustScanSubDirs, .userDropped]
        #expect(queue.sync { log.deliveries } == [[
            event("/a", .historyDone, 2), event("/a", rescan, 5), event("/b", rescan, 5), event("/b/6", .created, 6),
        ]])
    }

    @Test func nothingArrivesAfterStopping() {
        let sink = makeSink(limit: 100)
        queue.suspend()
        sink.receive([event("/a/1", .created, 1)])
        sink.setActive(false)
        sink.receive([event("/a/2", .created, 2)])
        queue.resume()
        #expect(queue.sync { log.deliveries }.isEmpty)

        sink.setActive(true)
        sink.receive([event("/a/3", .created, 3)])
        #expect(queue.sync { log.deliveries } == [[event("/a/3", .created, 3)]])
    }
}
