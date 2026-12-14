import Foundation

/// 앱 종료 요청을 큐의 직렬 callbackQueue에서 처리한다. 진행률 창과 충돌 질문은 계속 동작한다.
public final class FileOperationQuitGuard {
    public enum Choice {
        case keepWorking, finishThenQuit, cancelThenQuit
    }

    private let queue: FileOperationQueue
    private let quit: () -> Void
    private var progress: Observation?
    private var completion: Observation?
    public private(set) var isWaiting = false

    public init(queue: FileOperationQueue, quit: @escaping () -> Void) {
        self.queue = queue
        self.quit = quit
        progress = queue.observe { [weak self] _ in self?.quitIfReady() }
        completion = queue.observeCompletions { [weak self] result in
            // 실패 안내가 닫히기 전에 종료하거나 다시 시도할 기회를 잃지 않게 한다.
            if !result.failures.isEmpty { self?.isWaiting = false }
        }
    }

    public var needsConfirmation: Bool { queue.hasUnfinishedOperations }

    public func choose(_ choice: Choice) {
        isWaiting = choice != .keepWorking
        switch choice {
        case .keepWorking: return
        case .finishThenQuit:
            for item in queue.snapshots where item.state == .paused { queue.resume(item.id) }
        case .cancelThenQuit:
            queue.cancelAll()
        }
        // 종료 확인 창이 떠 있는 동안 이미 끝났을 수도 있다.
        queue.callbackQueue.async { [weak self] in self?.quitIfReady() }
    }

    private func quitIfReady() {
        guard isWaiting, !queue.hasUnfinishedOperations else { return }
        isWaiting = false
        quit()
    }
}
