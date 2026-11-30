import Foundation

/// 파일 작업의 실행 취소·복귀 목록. `NSUndoManager`와 무관하다.
/// 편집 메뉴는 `undoMenuTitle`/`redoMenuTitle`과 `canUndo`/`canRedo`를 보고, 실행은
/// `FileOperationQueue.undo()`/`redo()`로 한다(되돌리기도 파일 작업이라 큐에서 돈다).
/// 스레드 안전하다. 변경 알림은 `callbackQueue`에서 온다.
public final class FileUndoStack {
    private let lock = NSLock()
    private var undoRecords: [FileOperationRecord] = []
    private var redoRecords: [FileOperationRecord] = []
    private let limit: Int
    private let observers: QueuedObservers<Void>

    public init(limit: Int = 100, callbackQueue: DispatchQueue = .main) {
        self.limit = max(1, limit)
        observers = QueuedObservers(queue: callbackQueue)
    }

    // MARK: - 상태

    public var canUndo: Bool { read { !undoRecords.isEmpty } }
    public var canRedo: Bool { read { !redoRecords.isEmpty } }

    /// 다음에 실행 취소할 작업의 이름. 예: "이동 실행 취소". 없으면 nil.
    public var undoActionName: String? { read { undoRecords.last?.undoActionName } }
    /// 예: "이동 실행 복귀".
    public var redoActionName: String? { read { redoRecords.last?.redoActionName } }

    /// 편집 메뉴 제목. 할 것이 없으면 "실행 취소"/"실행 복귀".
    public var undoMenuTitle: String { undoActionName ?? "실행 취소" }
    public var redoMenuTitle: String { redoActionName ?? "실행 복귀" }

    public var undoRecordsSnapshot: [FileOperationRecord] { read { undoRecords } }
    public var redoRecordsSnapshot: [FileOperationRecord] { read { redoRecords } }

    /// 목록이 바뀔 때마다 `callbackQueue`에서 불린다. 받은 뒤 위 속성을 읽는다.
    public func observe(_ handler: @escaping () -> Void) -> Observation {
        observers.add { _ in handler() }
    }

    // MARK: - 변경

    /// 새로 끝난 작업을 넣는다. 실행 복귀 목록은 비운다(새 작업이 끼어들면 복귀할 수 없다).
    /// 되돌릴 것이 없는 기록은 무시한다.
    public func register(_ record: FileOperationRecord) {
        guard record.isUndoable else { return }
        change {
            push(record, onto: &undoRecords)
            redoRecords.removeAll()
        }
    }

    public func removeAll() {
        change {
            undoRecords.removeAll()
            redoRecords.removeAll()
        }
    }

    func popUndo() -> FileOperationRecord? {
        var record: FileOperationRecord?
        change { record = undoRecords.popLast() }
        return record
    }

    func popRedo() -> FileOperationRecord? {
        var record: FileOperationRecord?
        change { record = redoRecords.popLast() }
        return record
    }

    /// 실행 취소·복귀가 끝난 뒤 결과를 반대쪽 목록에 넣을 때 쓴다(복귀 목록을 비우지 않는다).
    func pushUndo(_ record: FileOperationRecord) {
        guard record.isUndoable else { return }
        change { push(record, onto: &undoRecords) }
    }

    func pushRedo(_ record: FileOperationRecord) {
        guard record.isUndoable else { return }
        change { push(record, onto: &redoRecords) }
    }

    // MARK: - 내부

    private func push(_ record: FileOperationRecord, onto list: inout [FileOperationRecord]) {
        list.append(record)
        if list.count > limit { list.removeFirst(list.count - limit) }
    }

    private func read<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func change(_ body: () -> Void) {
        lock.lock()
        body()
        lock.unlock()
        observers.notify(())
    }
}
