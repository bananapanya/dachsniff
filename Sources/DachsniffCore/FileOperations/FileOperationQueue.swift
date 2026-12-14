import Foundation

/// 파일 작업 큐. 작업을 백그라운드에서 돌리고, 진행 상황과 결과를 `callbackQueue`에서 알린다.
///
/// 동시 실행 정책(`ConcurrencyPolicy`):
/// - `.perVolume`(기본): 데이터를 읽고 쓰는 작업(복사, 복제, 압축, 다른 볼륨으로의 이동)은 쓰는 쪽 볼륨마다
///   한 줄로 서서 들어온 순서대로 하나씩 돈다. 같은 디스크에서 여러 복사가
///   서로 헤드를 빼앗지 않게 하면서, USB로 복사하는 동안 내장 디스크 복사는 따로 진행된다.
///   즉시 끝나는 작업(이름 변경, 새 폴더, 가상본, 휴지통, 되돌려 놓기, 같은 볼륨 이동)은 줄을 서지 않고 바로
///   돈다. 긴 복사 뒤에서 이름 변경이 기다리지 않게 하기 위해서다.
///   실행 취소·복귀는 따로 한 줄에 서서 누른 순서대로 하나씩 돈다(뒤의 되돌리기가 앞의 결과에 기댄다).
/// - `.serial`: 모든 작업이 한 줄로 들어온 순서대로 돈다.
///
/// 공개 메서드는 아무 스레드에서나 불러도 된다. 콜백(진행 상황 구독, 완료, 충돌 해결자, 실행 취소 목록 알림)은
/// 모두 `callbackQueue`에서 온다. 완료 콜백 전에 실행 취소 목록이 먼저 갱신된다.
public final class FileOperationQueue {
    public enum ConcurrencyPolicy: Equatable {
        case perVolume
        case serial
    }

    public let callbackQueue: DispatchQueue
    public let policy: ConcurrencyPolicy
    public let undoStack: FileUndoStack

    private let lock = NSLock()
    /// 들어온 순서. 끝난 작업은 빠진다.
    private var tasks: [FileOperationTask] = []
    // 디스크 작업이 끝났어도 실패 안내와 잘라내기 처리가 끝나기 전에는 종료하지 않는다.
    private var unfinishedCount = 0
    private var publishScheduled = false
    private let snapshotObservers: QueuedObservers<[FileOperationSnapshot]>
    private let completionObservers: QueuedObservers<FileOperationResult>

    public init(
        callbackQueue: DispatchQueue = .main,
        policy: ConcurrencyPolicy = .perVolume,
        undoStack: FileUndoStack? = nil
    ) {
        self.callbackQueue = callbackQueue
        self.policy = policy
        self.undoStack = undoStack ?? FileUndoStack(callbackQueue: callbackQueue)
        snapshotObservers = QueuedObservers(queue: callbackQueue)
        completionObservers = QueuedObservers(queue: callbackQueue)
    }

    // MARK: - 작업

    /// 작업을 넣는다. `completion`은 끝나면(취소돼도) `callbackQueue`에서 한 번 불린다.
    @discardableResult
    public func add(
        _ operation: FileOperation,
        options: FileOperationOptions = FileOperationOptions(),
        completion: ((FileOperationResult) -> Void)? = nil
    ) -> FileOperationID {
        let callbackQueue = callbackQueue
        let context = FileOperationContext(
            kind: operation.kind,
            resolver: options.conflictResolver,
            confirmation: options.confirmation,
            retry: options.retry?.operation == operation ? options.retry?.selection : nil,
            defaultAction: options.defaultConflictAction,
            tuning: options.tuning,
            deliver: { callbackQueue.async(execute: $0) }
        )
        let lane = FileOperationLane.of(operation, policy: policy, tuning: options.tuning)
        let task = FileOperationTask(
            operation: operation, options: options, lane: lane, context: context, completion: completion
        )
        let id = task.id
        context.onProgress = { [weak self] progress in
            self?.mutate(id) { $0.progress = progress }
        }
        context.onStateChange = { [weak self] state in
            self?.mutate(id) { task in
                // 취소 중이라는 표시는 끝날 때까지 유지한다.
                if task.state != .cancelling { task.state = state }
            }
        }
        lock.lock()
        unfinishedCount += 1
        tasks.append(task)
        let ready = takeStartableTasks()
        lock.unlock()
        ready.forEach(start)
        schedulePublish()
        return id
    }

    /// 기다리는 작업은 바로 빠지고, 도는 작업은 지금 항목을 정리한 뒤 멈춘다. 둘 다 완료 콜백이 온다.
    public func cancel(_ id: FileOperationID) {
        lock.lock()
        guard let index = tasks.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return
        }
        let task = tasks[index]
        if task.hasStarted {
            lock.unlock()
            task.context.cancel()
            return
        }
        tasks.remove(at: index)
        lock.unlock()
        finishCancelled(task)
        schedulePublish()
    }

    private func finishCancelled(_ task: FileOperationTask) {
        let result = FileOperationResult(
            id: task.id, operation: task.operation, outcome: .cancelled, resultURLs: [], failures: [],
            record: FileOperationRecord(kind: task.operation.kind, effects: []),
            progress: task.progress, unreverted: task.operation.revertRecord
        )
        callbackQueue.async { [weak self] in self?.deliver(result, for: task) }
    }

    public func cancelAll() {
        // 실행 중인 항목의 취소가 다음 대기 작업을 깨우지 않도록 먼저 대기열을 비운다.
        lock.lock()
        let pending = tasks.filter { !$0.hasStarted }
        tasks.removeAll { !$0.hasStarted }
        let running = tasks
        lock.unlock()
        running.forEach { $0.context.cancel() }
        pending.forEach(finishCancelled)
        schedulePublish()
    }

    public var hasUnfinishedOperations: Bool {
        lock.lock()
        defer { lock.unlock() }
        return unfinishedCount > 0
    }

    /// 도는 작업만 멈출 수 있다. 다음 항목(큰 파일이면 다음 조각)에서 멈춘다.
    public func pause(_ id: FileOperationID) {
        runningTask(id)?.context.setPaused(true)
    }

    public func resume(_ id: FileOperationID) {
        runningTask(id)?.context.setPaused(false)
    }

    // MARK: - 관찰

    /// 끝나지 않은 작업들. 들어온 순서.
    public var snapshots: [FileOperationSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return tasks.map(\.snapshot)
    }

    /// 작업 목록·상태·진행률이 바뀌면 `callbackQueue`에서 불린다(0.1초 정도로 묶어서). 빈 배열이면 모두 끝났다.
    public func observe(_ handler: @escaping ([FileOperationSnapshot]) -> Void) -> Observation {
        snapshotObservers.add(handler)
    }

    /// 모든 작업의 완료. 폴더 다시 읽기 등에 쓴다. 각 작업의 `completion` 다음에 불린다.
    public func observeCompletions(_ handler: @escaping (FileOperationResult) -> Void) -> Observation {
        completionObservers.add(handler)
    }

    // MARK: - 실행 취소

    /// 마지막 작업을 되돌린다. 되돌릴 것이 없으면 nil. 결과는 실행 복귀 목록에 들어간다.
    @discardableResult
    public func undo(
        options: FileOperationOptions = FileOperationOptions(),
        completion: ((FileOperationResult) -> Void)? = nil
    ) -> FileOperationID? {
        guard let record = undoStack.popUndo() else { return nil }
        return revert(record, options: options, completion: completion) { [undoStack] result in
            if let remaining = result.unreverted { undoStack.pushUndo(remaining) }
            undoStack.pushRedo(result.record)
        }
    }

    /// 마지막으로 되돌린 작업을 다시 한다. 결과는 실행 취소 목록에 들어간다(복귀 목록은 유지).
    @discardableResult
    public func redo(
        options: FileOperationOptions = FileOperationOptions(),
        completion: ((FileOperationResult) -> Void)? = nil
    ) -> FileOperationID? {
        guard let record = undoStack.popRedo() else { return nil }
        return revert(record, options: options, completion: completion) { [undoStack] result in
            if let remaining = result.unreverted { undoStack.pushRedo(remaining) }
            undoStack.pushUndo(result.record)
        }
    }

    private func revert(
        _ record: FileOperationRecord,
        options: FileOperationOptions,
        completion: ((FileOperationResult) -> Void)?,
        register: @escaping (FileOperationResult) -> Void
    ) -> FileOperationID {
        var options = options
        options.registersUndo = false
        return add(.revert(record), options: options) { result in
            register(result)
            completion?(result)
        }
    }

    // MARK: - 실행

    /// 잠금 아래에서 부른다. 시작할 수 있는 작업을 고르고 시작 표시를 한다.
    private func takeStartableTasks() -> [FileOperationTask] {
        var busy = Set(tasks.filter(\.hasStarted).map(\.lane))
        var ready: [FileOperationTask] = []
        for task in tasks where !task.hasStarted {
            if task.lane != .immediate {
                guard !busy.contains(task.lane) else { continue }
                busy.insert(task.lane)
            }
            task.hasStarted = true
            task.state = .running
            ready.append(task)
        }
        return ready
    }

    private func start(_ task: FileOperationTask) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = FileOperationEngine(context: task.context).run(task.operation, id: task.id)
            self?.finish(task, with: result)
        }
    }

    private func finish(_ task: FileOperationTask, with result: FileOperationResult) {
        lock.lock()
        tasks.removeAll { $0.id == task.id }
        let ready = takeStartableTasks()
        lock.unlock()
        // 다음 작업을 시작하기 전에 결과부터 보낸다. 같은 줄의 다음 작업(이어지는 실행 취소)이 먼저 끝나
        // 실행 취소·복귀 목록에 거꾸로 쌓이지 않게 하기 위해서다.
        callbackQueue.async { [weak self] in self?.deliver(result, for: task) }
        ready.forEach(start)
        schedulePublish()
    }

    /// `callbackQueue`에서 부른다.
    private func deliver(_ result: FileOperationResult, for task: FileOperationTask) {
        if task.options.registersUndo { undoStack.register(result.record) }
        task.completion?(result)
        completionObservers.notifyOnQueue(result)
        lock.lock()
        unfinishedCount -= 1
        lock.unlock()
        schedulePublish()
    }

    private func runningTask(_ id: FileOperationID) -> FileOperationTask? {
        lock.lock()
        defer { lock.unlock() }
        return tasks.first { $0.id == id && $0.hasStarted }
    }

    private func mutate(_ id: FileOperationID, _ change: (FileOperationTask) -> Void) {
        lock.lock()
        if let task = tasks.first(where: { $0.id == id }) { change(task) }
        lock.unlock()
        schedulePublish()
    }

    /// 짧은 시간의 변경을 묶어 한 번에 알린다.
    private func schedulePublish() {
        lock.lock()
        guard !publishScheduled else {
            lock.unlock()
            return
        }
        publishScheduled = true
        lock.unlock()
        callbackQueue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.publishScheduled = false
            let snapshots = self.tasks.map(\.snapshot)
            self.lock.unlock()
            self.snapshotObservers.notifyOnQueue(snapshots)
        }
    }
}
