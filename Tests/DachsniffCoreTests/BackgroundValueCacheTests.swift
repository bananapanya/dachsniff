import Testing
import Foundation
@testable import DachsniffCore

@Suite struct BackgroundValueCacheTests {
    /// 부른 횟수와 알림을 모은다. 여러 스레드에서 불린다.
    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [String: Int] = [:]
        private var changes: [String] = []

        func called(_ key: String) {
            lock.withLock { calls[key, default: 0] += 1 }
        }

        func changed(_ key: String) {
            lock.withLock { changes.append(key) }
        }

        func count(_ key: String) -> Int {
            lock.withLock { calls[key, default: 0] }
        }

        var changed: [String] {
            lock.withLock { changes }
        }
    }

    /// 열어 줄 때까지 멈추는 읽기(동의를 기다리는 폴더 흉내).
    private final class Gate: @unchecked Sendable {
        let semaphore = DispatchSemaphore(value: 0)
        func open(_ count: Int = 1) { for _ in 0..<count { semaphore.signal() } }
    }

    private let deliver = DispatchQueue(label: "BackgroundValueCacheTests.deliver")

    private func makeCache(
        recorder: Recorder, gate: Gate? = nil, blockedKey: String = "blocked", countLimit: Int = .max,
        value: @escaping (String) -> String = { $0.uppercased() }
    ) -> BackgroundValueCache<String, String> {
        let cache = BackgroundValueCache<String, String>(deliverQueue: deliver, countLimit: countLimit) { key in
            recorder.called(key)
            if key == blockedKey { gate?.semaphore.wait() }
            return value(key)
        }
        cache.onChange = { recorder.changed($0) }
        return cache
    }

    /// 알림 큐에 쌓인 일을 다 처리하게 한다.
    private func drainDeliveries() {
        deliver.sync {}
    }

    @Test func resolvesInBackgroundAndCaches() {
        let recorder = Recorder()
        let cache = makeCache(recorder: recorder)

        #expect(cache.value(for: "a") == nil)
        #expect(cache.request("a"))
        #expect(cache.wait(for: ["a"], timeout: 5))
        drainDeliveries()

        #expect(cache.value(for: "a") == "A")
        #expect(!cache.request("a"))
        #expect(recorder.count("a") == 1)
        #expect(recorder.changed == ["a"])
    }

    @Test func blockedKeyHasOneOutstandingReadAndDoesNotBlockOthers() {
        let recorder = Recorder()
        let gate = Gate()
        let cache = makeCache(recorder: recorder, gate: gate)

        #expect(cache.request("blocked"))
        #expect(!cache.request("blocked"))
        #expect(!cache.refresh("blocked"))
        #expect(cache.isPending("blocked"))

        let started = Date()
        #expect(!cache.wait(for: ["blocked"], timeout: 0.2))
        #expect(Date().timeIntervalSince(started) < 2)

        cache.request("other")
        #expect(cache.wait(for: ["other"], timeout: 5))
        #expect(cache.value(for: "other") == "OTHER")
        #expect(cache.value(for: "blocked") == nil)

        gate.open()
        #expect(cache.wait(for: ["blocked"], timeout: 5))
        drainDeliveries()
        #expect(cache.value(for: "blocked") == "BLOCKED")
        #expect(!cache.isPending("blocked"))
        #expect(recorder.count("blocked") == 1)
        #expect(Set(recorder.changed) == ["blocked", "other"])
    }

    @Test func waitQueuesNotificationsBeforeReturningWithoutWaitingForDelivery() {
        let recorder = Recorder()
        let cache = makeCache(recorder: recorder)
        let keys = (0..<64).map { String($0) }
        deliver.suspend()
        for key in keys { cache.request(key) }
        let completed = cache.wait(for: keys, timeout: 5)
        let beforeDelivery = recorder.changed
        deliver.resume()
        drainDeliveries()

        #expect(completed)
        #expect(beforeDelivery.isEmpty)
        #expect(recorder.changed.sorted() == keys.sorted())
    }

    @Test func waitIgnoresKeysThatAreNotPending() {
        let cache = makeCache(recorder: Recorder())
        #expect(cache.wait(for: ["never-requested"], timeout: 0))
    }

    @Test func refreshKeepsOldValueAndNotifiesOnlyWhenChanged() {
        let recorder = Recorder()
        let current = Recorder()
        let cache = makeCache(recorder: recorder) { key in "\(key)-\(current.count(key))" }

        cache.request("a")
        cache.wait(for: ["a"], timeout: 5)
        #expect(cache.value(for: "a") == "a-0")

        // 값이 그대로면 알리지 않는다.
        #expect(cache.refresh("a"))
        cache.wait(for: ["a"], timeout: 5)
        drainDeliveries()
        #expect(recorder.changed == ["a"])

        // 값이 바뀌면 알리고, 새 값으로 바꾼다.
        current.called("a")
        #expect(cache.refresh("a"))
        cache.wait(for: ["a"], timeout: 5)
        drainDeliveries()
        #expect(cache.value(for: "a") == "a-1")
        #expect(recorder.changed == ["a", "a"])
        #expect(recorder.count("a") == 3)
    }

    @Test func retainsRecentlyReadValuesWhenOverCountLimit() {
        let recorder = Recorder()
        let cache = makeCache(recorder: recorder, countLimit: 2)

        for key in ["a", "b"] {
            cache.request(key)
            cache.wait(for: [key], timeout: 5)
        }
        #expect(cache.value(for: "a") == "A")

        cache.request("c")
        cache.wait(for: ["c"], timeout: 5)
        #expect(cache.value(for: "b") == nil)
        #expect(cache.value(for: "a") == "A")
        #expect(cache.value(for: "c") == "C")

        // 비운 값은 다시 요청하면 다시 읽는다.
        #expect(cache.request("b"))
        cache.wait(for: ["b"], timeout: 5)
        #expect(recorder.count("b") == 2)
    }
}
