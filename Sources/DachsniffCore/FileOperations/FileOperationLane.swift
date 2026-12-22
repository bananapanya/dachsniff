import Foundation

/// 작업이 어느 줄에 서는지. 같은 줄의 작업은 들어온 순서대로 하나씩 돈다.
enum FileOperationLane: Hashable {
    /// 즉시 끝나는 작업(이름 변경, 새 폴더, 가상본, 휴지통, 같은 볼륨 이동 등). 기다리지 않고 바로 돈다.
    case immediate
    /// 데이터를 실제로 읽고 쓰는 작업. 쓰는 쪽 볼륨마다 한 줄.
    case volume(dev_t)
    /// `.serial` 정책에서 모든 작업이 서는 한 줄.
    case single
    /// 실행 취소·복귀. 뒤의 되돌리기는 앞의 되돌리기가 끝난 상태에 기대므로(이름을 두 번 바꾼 뒤 ⌘Z 두 번)
    /// 들어온 순서대로 하나씩 돈다. 겹쳐 돌면 뒤의 것이 아직 되돌려지지 않은 항목을 찾지 못해 실패한다.
    case reverts

    static func of(
        _ operation: FileOperation,
        policy: FileOperationQueue.ConcurrencyPolicy,
        tuning: FileOperationContext.Tuning
    ) -> FileOperationLane {
        if policy == .serial { return .single }
        if case .revert = operation { return .reverts }
        guard let target = heavyTarget(operation, tuning: tuning) else { return .immediate }
        return FileSystemPrimitives.device(target).map { .volume($0) } ?? .immediate
    }

    /// 무거운 작업이면 쓰는 쪽 폴더. 가벼우면 nil.
    private static func heavyTarget(_ operation: FileOperation, tuning: FileOperationContext.Tuning) -> URL? {
        switch operation {
        case .copy(_, let folder), .extract(_, let folder, _), .newFile(let folder, _, _):
            return folder
        case .copyEach(let copies):
            return copies.first?.destination.deletingLastPathComponent()
        case .duplicate(let urls), .compress(let urls):
            return urls.first?.deletingLastPathComponent()
        case .move(let urls, let folder):
            let instant = !tuning.forcesCrossVolumeMoves && FileSystemPrimitives.sameVolume(urls, folder)
            return instant ? nil : folder
        case .revert:
            return nil
        case .group, .batchRename, .deleteTrash, .rename, .newFolder, .makeAlias, .moveToTrash, .restoreFromTrash:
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
        FileOperationSnapshot(id: id, operation: operation, state: state, progress: progress, hasStarted: hasStarted)
    }
}

/// 작업을 넣을 때의 선택.
public struct FileOperationOptions {
    /// 충돌을 물을 곳. nil이면 `defaultConflictAction`을 쓴다.
    public var conflictResolver: FileConflictResolver?
    /// 지정하지 않으면 경고가 필요한 작업은 진행하지 않는다.
    public var confirmation: FileOperationConfirmation?
    public var retry: FileOperationRetry?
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
