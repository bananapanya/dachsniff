import Foundation

/// 한 번의 재시도 단위. 병합 폴더는 실패한 자식만 다시 방문해야 한다.
/// 완료한 파일, 건너뛴 파일과 나중에 생긴 파일은 재시도 대상에 포함하지 않는다.
public struct FileOperationRetry: Equatable {
    public let operation: FileOperation
    let selection: RetrySelection
}

struct RetrySelection: Equatable {
    var children: [String: [URL]] = [:]
    private var identities: [String: FileItemIdentity] = [:]

    mutating func remember(_ url: URL) {
        if identities[url.path] == nil { identities[url.path] = FileItemIdentity(url) }
    }

    func check(_ url: URL) throws {
        if let expected = identities[url.path], FileItemIdentity(url) != expected {
            throw FileOperationError(.itemChanged, url: url)
        }
    }
}

extension FileOperationEngine {
    /// 오류의 URL은 원본 대신 충돌한 대상이나 상위 폴더일 수 있어 실행하던 항목을 따로 기록한다.
    func retryPlan(for operation: FileOperation) -> FileOperationRetry? {
        guard !failures.isEmpty, operation.revertRecord == nil else { return nil }
        if case .deleteTrash = operation { return nil }
        if case .extract = operation, !effects.isEmpty { return nil }
        let retry: FileOperation
        if failedSources.isEmpty {
            // 쓰기 전 실패 또는 압축처럼 전체가 한 결과인 작업.
            retry = operation
        } else {
            switch operation {
            case .copy(_, let folder): retry = .copy(failedSources, to: folder)
            case .move(_, let folder): retry = .move(failedSources, to: folder)
            case .copyEach(let copies):
                let paths = Set(failedSources.map(\.path))
                retry = .copyEach(copies.filter { paths.contains($0.source.path) })
            case .batchRename(let changes):
                let paths = Set(failedSources.map(\.path))
                retry = .batchRename(changes.filter { paths.contains($0.url.path) })
            case .group:
                guard let folder = resultURLs.first else { return nil }
                retrySelection.remember(folder)
                retry = .move(failedSources, to: folder)
            case .duplicate: retry = .duplicate(failedSources)
            case .makeAlias(_, let folder): retry = .makeAlias(failedSources, in: folder)
            case .moveToTrash: retry = .moveToTrash(failedSources)
            case .restoreFromTrash(let items):
                let paths = Set(failedSources.map(\.path))
                retry = .restoreFromTrash(items.filter { paths.contains($0.originalURL.path) })
            default: retry = operation
            }
        }
        if case .restoreFromTrash(let items) = retry {
            for item in items { retrySelection.remember(item.trashURL) }
        } else {
            for url in retry.sourceURLs { retrySelection.remember(url) }
        }
        switch retry {
        case .group(_, let folder, _), .newFile(let folder, _, _), .extract(_, let folder, _):
            retrySelection.remember(folder)
        default: break
        }
        return FileOperationRetry(operation: retry, selection: retrySelection)
    }
}

extension FileOperationResult {
    /// 실행 취소·복귀는 양쪽 목록을 함께 갱신한다. 다른 작업이 추가되었으면 그 작업을 대신 되돌리지 않는다.
    public func canRetryRevert(on stack: FileUndoStack, redo: Bool) -> Bool {
        guard let unreverted, !failures.isEmpty, outcome == .completed else { return false }
        let current = redo ? stack.redoRecordsSnapshot.last : stack.undoRecordsSnapshot.last
        return current?.id == unreverted.id
    }
}
