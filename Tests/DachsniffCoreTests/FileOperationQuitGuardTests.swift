import Foundation
import Testing
@testable import DachsniffCore

@Suite struct FileOperationQuitGuardTests {
    @Test(arguments: [FileOperationQuitGuard.Choice.finishThenQuit, .cancelThenQuit, .keepWorking])
    func quitWaitsForCleanupAndCallbacks(choice: FileOperationQuitGuard.Choice) async throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("src/a")
        try sandbox.file("dest/a")
        let second = try sandbox.file("src/b")
        let log = Recorder<String>()
        let queue = sandbox.queue
        let guardObject = FileOperationQuitGuard(queue: queue) {
            #expect(!queue.hasUnfinishedOperations)
            log.append("종료")
        }
        let gate = ConflictGate()
        let options = FileOperationOptions(conflictResolver: gate.resolver)
        queue.add(.copy([file], to: sandbox.url("dest")), options: options) { _ in log.append("첫째") }
        queue.add(.copy([second], to: sandbox.url("dest"))) { _ in log.append("둘째") }
        try #require(await waitUntil { gate.wasAsked })
        #expect(guardObject.needsConfirmation)
        sandbox.callbackQueue.sync { guardObject.choose(choice) }
        if choice != .cancelThenQuit {
            #expect(log.values.isEmpty)
            gate.open()
        }
        try #require(await waitUntil { !queue.hasUnfinishedOperations })
        #expect(sandbox.exists("dest/b") == (choice != .cancelThenQuit))
        if choice == .keepWorking {
            #expect(log.values == ["첫째", "둘째"])
        } else {
            #expect(await waitUntil { log.values.count == 3 })
            #expect(log.values.last == "종료")
        }
        withExtendedLifetime(guardObject) {}
    }

    @Test func failureCancelsScheduledQuit() async throws {
        let sandbox = try FileOperationSandbox()
        let log = Recorder<String>()
        let queue = sandbox.queue
        let guardObject = FileOperationQuitGuard(queue: queue) { log.append("종료") }
        sandbox.callbackQueue.sync {
            queue.add(.duplicate([sandbox.url("absent")]))
            guardObject.choose(.finishThenQuit)
        }
        try #require(await waitUntil { !queue.hasUnfinishedOperations })
        #expect(sandbox.callbackQueue.sync { !guardObject.isWaiting })
        #expect(log.values.isEmpty)
    }
}
