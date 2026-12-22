import Foundation

/// 대상 폴더에 같은 이름의 항목이 있을 때 할 일.
public enum ConflictAction: Equatable {
    /// 기존 항목을 휴지통으로 보내고(휴지통이 없는 볼륨이면 삭제) 새 항목을 놓는다.
    case replace
    /// 이 항목은 건너뛴다.
    case skip
    /// 새 항목을 "이름 2"처럼 다른 이름으로 놓는다.
    case keepBoth
    /// 폴더끼리일 때만: 안의 항목을 기존 폴더에 합친다. 안에서 또 겹치면 다시 묻는다.
    /// 폴더끼리가 아닌 충돌에 주면 `keepBoth`로 처리한다.
    case merge
    /// 작업 전체를 멈춘다. 이미 끝난 항목은 그대로 두고 실행 취소할 수 있다.
    case stop
}

/// 충돌 대화상자에 보여 줄 정보.
public struct FileConflict: Equatable {
    public let kind: FileOperationKind
    public let source: URL
    /// 이미 있는 항목.
    public let existing: URL
    public let sourceIsDirectory: Bool
    public let existingIsDirectory: Bool
    public let sourceModified: Date?
    public let existingModified: Date?
    /// 파일이면 크기, 폴더면 nil.
    public let sourceSize: Int64?
    public let existingSize: Int64?

    /// 폴더끼리라 병합을 고를 수 있는지.
    public let canMerge: Bool

    /// 대치를 고를 수 있는지. 기존 항목이 원본을 품은 폴더라면 대치할 수 없다.
    public let canReplace: Bool

    init(kind: FileOperationKind, source: URL, existing: URL) {
        self.kind = kind
        self.source = source
        self.existing = existing
        sourceIsDirectory = FileSystemPrimitives.isDirectory(source)
        existingIsDirectory = FileSystemPrimitives.isDirectory(existing)
        canMerge = sourceIsDirectory && existingIsDirectory
            && !FileSystemPrimitives.isPackage(source) && !FileSystemPrimitives.isPackage(existing)
        sourceModified = FileSystemPrimitives.modificationDate(source)
        existingModified = FileSystemPrimitives.modificationDate(existing)
        sourceSize = sourceIsDirectory ? nil : FileSystemPrimitives.fileSize(source)
        existingSize = existingIsDirectory ? nil : FileSystemPrimitives.fileSize(existing)
        canReplace = !FileSystemPrimitives.isSameOrDescendant(source, of: existing)
    }
}

/// 사용자의 답.
public struct ConflictResolution: Equatable {
    public var action: ConflictAction
    /// "나머지 모두에 적용". 병합은 폴더 충돌에만, 다른 답은 모든 충돌에 적용한다
    /// (단 병합을 모두에 적용한 뒤라면 폴더 충돌은 계속 병합한다).
    public var applyToAll: Bool

    public init(_ action: ConflictAction, applyToAll: Bool = false) {
        self.action = action
        self.applyToAll = applyToAll
    }
}

/// 충돌 해결자. 큐의 `callbackQueue`에서 불린다. `reply`는 정확히 한 번, 아무 스레드에서나 부른다.
/// 답을 기다리는 동안 작업은 멈춰 있고, 그 사이 작업을 취소하면 답 없이 끝난다.
public typealias FileConflictResolver = (_ conflict: FileConflict, _ reply: @escaping (ConflictResolution) -> Void) -> Void

/// "모두에 적용"을 기억하고 답을 실제 동작으로 정리한다.
struct ConflictMemory {
    private var forFiles: ConflictAction?
    private var forFolders: ConflictAction?

    func remembered(for conflict: FileConflict) -> ConflictAction? {
        conflict.canMerge ? (forFolders ?? forFiles) : forFiles
    }

    mutating func remember(_ resolution: ConflictResolution) {
        guard resolution.applyToAll else { return }
        if resolution.action == .merge {
            forFolders = .merge
        } else {
            forFiles = resolution.action
        }
    }

    /// 고를 수 없는 답을 고칠 수 있는 답으로 바꾼다.
    static func normalized(_ action: ConflictAction, for conflict: FileConflict) -> ConflictAction {
        if action == .merge, !conflict.canMerge { return .keepBoth }
        return action
    }
}
