import Foundation

/// 작업이 어느 줄에 서는지. 같은 줄의 작업은 들어온 순서대로 하나씩 돈다.
enum FileOperationLane: Hashable {
    /// 즉시 끝나는 작업(이름 변경, 새 폴더, 가상본, 휴지통, 같은 볼륨 이동 등). 기다리지 않고 바로 돈다.
    case immediate
    /// 데이터를 실제로 읽고 쓰는 작업. 쓰는 쪽 볼륨마다 한 줄.
    case volume(dev_t)
    /// `.serial` 정책에서 모든 작업이 서는 한 줄.
    case single

    static func of(
        _ operation: FileOperation,
        policy: FileOperationQueue.ConcurrencyPolicy,
        tuning: FileOperationContext.Tuning
    ) -> FileOperationLane {
        if policy == .serial { return .single }
        guard let target = heavyTarget(operation, tuning: tuning) else { return .immediate }
        return FileSystemPrimitives.device(target).map { .volume($0) } ?? .immediate
    }

    /// 무거운 작업이면 쓰는 쪽 폴더. 가벼우면 nil.
    private static func heavyTarget(_ operation: FileOperation, tuning: FileOperationContext.Tuning) -> URL? {
        switch operation {
        case .copy(_, let folder):
            return folder
        case .duplicate(let urls), .compress(let urls):
            return urls.first?.deletingLastPathComponent()
        case .move(let urls, let folder):
            let instant = !tuning.forcesCrossVolumeMoves
                && urls.allSatisfy { FileSystemPrimitives.sameVolume($0, folder) }
            return instant ? nil : folder
        case .revert(let record):
            // 다른 볼륨으로 되돌려 옮기는 효과가 있으면 그 볼륨 줄에 선다.
            for case let .moved(from, to) in record.effects {
                let folder = from.deletingLastPathComponent()
                if tuning.forcesCrossVolumeMoves || !FileSystemPrimitives.sameVolume(to, folder) { return folder }
            }
            return nil
        case .rename, .newFolder, .makeAlias, .moveToTrash, .restoreFromTrash:
            return nil
        }
    }
}

/// 큐 안의 작업 하나. 상태는 큐의 잠금 아래에서만 바꾼다.
final class FileOperationTask {
    let id = FileOperationID()
    let operation: FileOperation
    let options: FileOperationOptions
    let lane: FileOperationLane
    let context: FileOperationContext
    let completion: ((FileOperationResult) -> Void)?
    var state: FileOperationSnapshot.State = .pending
    var progress = FileOperationProgress()
    var hasStarted = false

    init(
        operation: FileOperation,
        options: FileOperationOptions,
        lane: FileOperationLane,
        context: FileOperationContext,
        completion: ((FileOperationResult) -> Void)?
    ) {
        self.operation = operation
        self.options = options
        self.lane = lane
        self.context = context
        self.completion = completion
    }

    var snapshot: FileOperationSnapshot {
        FileOperationSnapshot(id: id, operation: operation, state: state, progress: progress)
    }
}

/// 작업을 넣을 때의 선택.
public struct FileOperationOptions {
    /// 충돌을 물을 곳. nil이면 `defaultConflictAction`을 쓴다.
    public var conflictResolver: FileConflictResolver?
    /// 해결자가 없을 때의 정책. 기본은 아무것도 잃지 않는 "둘 다 유지".
    public var defaultConflictAction: ConflictAction
    /// 끝난 뒤 실행 취소 목록에 넣을지.
    public var registersUndo: Bool
    /// 테스트용 조정.
    var tuning = FileOperationContext.Tuning()

    public init(
        conflictResolver: FileConflictResolver? = nil,
        defaultConflictAction: ConflictAction = .keepBoth,
        registersUndo: Bool = true
    ) {
        self.conflictResolver = conflictResolver
        self.defaultConflictAction = defaultConflictAction
        self.registersUndo = registersUndo
    }
}
