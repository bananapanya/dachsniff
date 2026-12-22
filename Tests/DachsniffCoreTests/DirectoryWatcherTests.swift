import Testing
import Foundation
@testable import DachsniffCore

/// 콜백으로 받은 변경을 모은다.
final class ChangeRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var changes: [DirectoryWatcher.Change] = []

    func record(_ change: DirectoryWatcher.Change) {
        lock.lock()
        changes.append(change)
        lock.unlock()
    }

    var all: [DirectoryWatcher.Change] {
        lock.lock()
        defer { lock.unlock() }
        return changes
    }

    var names: Set<String> {
        all.reduce(into: Set<String>()) { $0.formUnion($1.changedNames) }
    }

    func reset() {
        lock.lock()
        changes.removeAll()
        lock.unlock()
    }
}

@Suite final class DirectoryWatcherTests {
    private let tree: TemporaryTree
    private let queue = DispatchQueue(label: "test.watcher")

    init() throws {
        tree = try TemporaryTree("watcher")
        try tree.makeFile("watched/existing.txt")
        try tree.makeFile("other/elsewhere.txt")
    }

    private func watch(_ relative: String, _ recorder: ChangeRecorder) -> DirectoryWatcher {
        // 심볼릭 링크가 섞인 경로(/var/...)를 줘도 동작하는지 함께 본다.
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(tree.root.lastPathComponent).appendingPathComponent(relative)
        return DirectoryWatcher(directory: url, coalescingInterval: 0.05, queue: queue) { recorder.record($0) }
    }

    /// 스트림이 교체되어 자리 잡을 시간을 준다.
    private func settle() async {
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    @Test func reportsCreateDeleteAndRename() async throws {
        let recorder = ChangeRecorder()
        let watcher = watch("watched", recorder)
        await settle()

        try tree.makeFile("watched/new.txt")
        #expect(await eventually { recorder.names.contains("new.txt") })

        recorder.reset()
        try tree.remove("watched/existing.txt")
        #expect(await eventually { recorder.names.contains("existing.txt") })

        recorder.reset()
        try tree.move("watched/new.txt", "watched/renamed.txt")
        #expect(await eventually { recorder.names.isSuperset(of: ["new.txt", "renamed.txt"]) })
        withExtendedLifetime(watcher) {}
    }

    @Test func ignoresChangesOutsideTheFolderAndDeeperInside() async throws {
        try tree.makeDirectory("watched/sub")
        let recorder = ChangeRecorder()
        let watcher = watch("watched", recorder)
        await settle()

        try tree.makeFile("other/noise.txt")
        try tree.makeFile("watched/sub/deep.txt")
        try tree.makeFile("watched/marker.txt")

        #expect(await eventually { recorder.names.contains("marker.txt") })
        #expect(!recorder.names.contains("noise.txt"))
        #expect(!recorder.names.contains("deep.txt"))
        withExtendedLifetime(watcher) {}
    }

    @Test func coalescesABurstIntoFewCallbacks() async throws {
        let recorder = ChangeRecorder()
        let watcher = DirectoryWatcher(
            directory: tree.url("watched"), coalescingInterval: 0.5, queue: queue
        ) { recorder.record($0) }
        await settle()

        for number in 0..<20 { try tree.makeFile("watched/burst\(number).txt") }

        #expect(await eventually { recorder.names.count >= 20 })
        #expect(recorder.all.count <= 5)
        withExtendedLifetime(watcher) {}
    }

    @Test func reportsWhenTheFolderItselfGoesAway() async throws {
        let recorder = ChangeRecorder()
        let watcher = watch("watched", recorder)
        await settle()

        try tree.move("watched", "moved-away")

        #expect(await eventually { recorder.all.contains(where: \.directoryChanged) })
        withExtendedLifetime(watcher) {}
    }

    /// 폴더를 읽기 시작하면서 만들면, 읽는 사이의 변경이 모두 와야 한다. 등록보다 먼저 지나간 변경은 폴더를 다시 읽으라는 알림으로 온다.
    @Test func reportsChangesMadeRightAfterItIsCreated() async throws {
        let recorders = (0..<10).map { _ in ChangeRecorder() }
        var watchers: [DirectoryWatcher] = []
        for (index, recorder) in recorders.enumerated() {
            watchers.append(watch("watched", recorder))
            try tree.makeFile("watched/now\(index).txt")
        }
        for (index, recorder) in recorders.enumerated() {
            #expect(await eventually {
                recorder.names.contains("now\(index).txt") || recorder.all.contains(where: \.directoryChanged)
            }, "\(index)")
        }
        withExtendedLifetime(watchers) {}
    }

    /// 다른 폴더를 보느라 스트림이 돌고 있어도, 새로 연 폴더의 지난 변경은 알리지 않는다.
    @Test func doesNotReportWhatHappenedBeforeItWasCreated() async throws {
        let quiet = watch("other", ChangeRecorder())
        await settle()
        // 지난 변경에 모두 번호가 매겨질 때까지 따로 지켜본다.
        let observer = DirectoryWatchCenter(), old = ChangeRecorder()
        let token = observer.register(path: CanonicalPath.resolve(tree.url("watched").path), since: FileEventStream.currentEventID) { old.record($0) }
        for number in 0..<20 { try tree.makeFile("watched/old\(number).txt") }
        #expect(await eventually { old.names.count >= 20 })
        observer.unregister(token)

        let recorder = ChangeRecorder()
        let watcher = watch("watched", recorder)
        await settle()
        try tree.makeFile("watched/new.txt")

        #expect(await eventually { recorder.names.contains("new.txt") })
        #expect(recorder.names == ["new.txt"])
        withExtendedLifetime((quiet, watcher)) {}
    }

    /// 응답하지 않는 볼륨 때문에 감시 큐가 멈춰도 등록하는 쪽은 기다리지 않는다.
    @Test func registeringDoesNotWaitForAStuckStream() async throws {
        let center = DirectoryWatchCenter()
        let stuck = DispatchSemaphore(value: 0), entered = ChangeRecorder(), recorder = ChangeRecorder()
        let path = CanonicalPath.resolve(tree.url("watched").path)
        let first = center.register(path: path, since: FileEventStream.currentEventID) {
            entered.record($0)
            if entered.all.count == 1 { stuck.wait() }
        }
        try tree.makeFile("watched/one.txt")
        #expect(await eventually { !entered.all.isEmpty })

        let registered = ChangeRecorder()
        let other = CanonicalPath.resolve(tree.url("other").path)
        DispatchQueue.global().async(execute: DispatchWorkItem {
            _ = center.register(path: other, since: FileEventStream.currentEventID) { recorder.record($0) }
            registered.record(.init())
        })
        let returned = await eventually(timeout: 5) { !registered.all.isEmpty }
        center.unregister(first)
        stuck.signal()
        #expect(returned)
        try tree.makeFile("other/two.txt")
        #expect(await eventually { recorder.names.contains("two.txt") })
    }

    /// 다른 폴더의 감시가 생기고 사라져도 보고 있는 폴더의 변경은 빠지지 않고, 스트림은 쌓이지 않는다.
    @Test func changesSurviveWhileOtherFoldersComeAndGo() async throws {
        let center = DirectoryWatchCenter(sourceLimit: 3, overlap: 0.5), recorder = ChangeRecorder()
        let watched = CanonicalPath.resolve(tree.url("watched").path), other = CanonicalPath.resolve(tree.url("other").path)
        let token = center.register(path: watched, since: FileEventStream.currentEventID) { recorder.record($0) }
        var others: [Int] = []
        for number in 0..<60 {
            others.append(center.register(path: other + "/\(number)", since: FileEventStream.currentEventID) { _ in })
            try tree.makeFile("watched/n\(number).txt")
            try await Task.sleep(nanoseconds: 15_000_000)
            if others.count > 5 { center.unregister(others.removeFirst()) }
        }
        others.forEach(center.unregister)
        #expect(await eventually { recorder.names.count >= 60 })
        #expect(await eventually { center.sourceCount <= 3 })
        center.unregister(token)
        #expect(await eventually { center.sourceCount == 0 })
    }

    /// 이미 보는 폴더에 늦게 등록되어도, 만든 뒤의 변경을 모른 채 지나가지 않는다.
    @Test func lateRegistrationLearnsWhatItMissed() async throws {
        let center = DirectoryWatchCenter(), first = ChangeRecorder(), second = ChangeRecorder()
        let watched = CanonicalPath.resolve(tree.url("watched").path)
        _ = center.register(path: watched, since: FileEventStream.currentEventID) { first.record($0) }
        await settle()
        let created = FileEventStream.currentEventID
        try tree.makeFile("watched/missed.txt")
        #expect(await eventually { first.names.contains("missed.txt") })
        _ = center.register(path: watched, since: created) { second.record($0) }
        #expect(await eventually { second.all.contains(where: \.directoryChanged) })
        #expect(center.sourceCount == 1)
    }

    @Test func manyWatchersShareAndStopAfterCancel() async throws {
        let first = ChangeRecorder()
        let second = ChangeRecorder()
        let watcherA = watch("watched", first)
        let watcherB = watch("other", second)
        await settle()

        try tree.makeFile("other/b.txt")
        #expect(await eventually { second.names.contains("b.txt") })
        #expect(!first.names.contains("b.txt"))

        watcherA.cancel()
        await settle()
        try tree.makeFile("watched/after-cancel.txt")
        try tree.makeFile("other/still.txt")
        #expect(await eventually { second.names.contains("still.txt") })
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(!first.names.contains("after-cancel.txt"))
        withExtendedLifetime(watcherB) {}
    }
}
