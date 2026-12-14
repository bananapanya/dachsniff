import Foundation

extension FileOperationQueue {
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
}
