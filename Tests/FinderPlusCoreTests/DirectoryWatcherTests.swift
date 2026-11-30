import Testing
import Foundation
@testable import FinderPlusCore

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
