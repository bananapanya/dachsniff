import Foundation

/// 진행률. 전체 크기는 미리 세기(preflight)가 끝나야 알 수 있어 그 전까지 nil이다.
/// 항목 수는 폴더 안의 항목까지 센다. 같은 볼륨 이동·휴지통처럼 즉시 끝나는 작업은 최상위 항목만 센다.
public struct FileOperationProgress: Equatable {
    public var completedItems: Int = 0
    public var totalItems: Int?
    public var completedBytes: Int64 = 0
    public var totalBytes: Int64?
    /// 지금 처리 중인 항목(폴더 안의 파일일 수 있다).
    public var currentItem: URL?

    public init() {}

    /// 0...1. 전체를 모르면 nil(막대를 "불확정"으로 그린다). 바이트가 있으면 바이트 기준.
    public var fractionCompleted: Double? {
        if let totalBytes, totalBytes > 0 {
            return min(1, Double(completedBytes) / Double(totalBytes))
        }
        if let totalItems, totalItems > 0 {
            return min(1, Double(completedItems) / Double(totalItems))
        }
        return nil
    }
}

/// 큐 안의 작업 식별자.
public struct FileOperationID: Hashable {
    let rawValue: UUID

    init() {
        rawValue = UUID()
    }
}

/// 진행률 UI에 보여 줄 작업 하나의 상태.
public struct FileOperationSnapshot: Equatable {
    public enum State: Equatable {
        /// 같은 볼륨의 앞 작업이 끝나기를 기다린다.
        case pending
        case running
        case paused
        /// 충돌 해결자의 답을 기다린다.
        case waitingForConflict
        /// 취소를 요청했고 정리 중이다.
        case cancelling
    }

    public let id: FileOperationID
    public let operation: FileOperation
    public var state: State
    public var progress: FileOperationProgress
    public var hasStarted = true

    public var title: String { operation.progressTitle }
}

/// 작업이 어떻게 끝났는지.
public enum FileOperationOutcome: Equatable {
    /// 끝까지 갔다(일부 항목이 실패했을 수 있다: `failures`).
    case completed
    /// 사용자가 취소했다.
    case cancelled
    /// 충돌 대화상자에서 "중단"을 골랐다.
    case stopped
}

/// 끝난 작업의 결과. 완료 콜백으로 받는다.
public struct FileOperationResult: Equatable {
    public let id: FileOperationID
    public let operation: FileOperation
    public let outcome: FileOperationOutcome
    /// UI가 작업 뒤에 선택할 항목(복사본, 옮긴 항목, 새 폴더, 압축 파일 등).
    public let resultURLs: [URL]
    /// 항목별 실패. 다른 항목은 계속 진행했다.
    public let failures: [FileOperationError]
    /// 실제로 일어난 효과. 실행 취소에 쓴다.
    public let record: FileOperationRecord
    /// 끝났을 때의 진행률. "n개 항목 복사됨" 같은 요약에 쓴다.
    public let progress: FileOperationProgress
    /// 되돌리기(revert)에서 되돌리지 못한 효과. 실행 취소 목록에 다시 넣는다.
    let unreverted: FileOperationRecord?
    public internal(set) var retry: FileOperationRetry? = nil
    public internal(set) var completedMoveSources: [URL] = []
    /// `affectedFolders`의 `FolderKey`. 디스크를 읽어야 알 수 있어, 폴더가 수천 개인 복사가 끝날 때 화면이 멈추지 않게
    /// 작업 스레드에서 미리 구해 둔다. 시작하지 않고 취소한 작업이면 비어 있다.
    public internal(set) var affectedFolderKeys: Set<String> = []
}
