import Foundation

/// 작업 하나를 호출한 스레드에서 끝까지 실행한다. 큐가 백그라운드 스레드에서 부른다.
/// 일어난 효과를 순서대로 모아 실행 취소 기록을 만든다. 한 항목의 실패는 기록하고 다음 항목으로 넘어간다.
final class FileOperationEngine {
    let context: FileOperationContext
    /// 스레드마다 따로 쓰기 위해 공유 인스턴스(`default`)를 쓰지 않는다.
    let fileManager = FileManager()
    var effects: [FileEffect] = []
    var failures: [FileOperationError] = []
    /// 대상 볼륨이 담지 못해 빼고 복사한 파일. 다시 시도해도 같으므로 `failures`와 따로 모아 끝에 함께 알린다.
    var leftOut: [FileOperationError] = []
    var resultURLs: [URL] = []
    var unreverted: FileOperationRecord?
    private var identities: [FileItemIdentity?] = []
    var failedSources: [URL] = []
    var retrySelection: RetrySelection
    var completedMoveSources: [URL] = []
    /// 미리 골라 둔 대치. 그런 작업에서만 있다.
    var chosenReplacements: ChosenReplacements?
    /// 볼륨마다의 파일 크기 한도. 한도가 없으면 값이 nil이다.
    var fileSizeLimits: [dev_t: Int64?] = [:]

    init(context: FileOperationContext) {
        self.context = context
        retrySelection = context.retry ?? RetrySelection()
    }

    func run(_ requested: FileOperation, id: FileOperationID) -> FileOperationResult {
        let operation = requested.withoutNestedSources
        unreverted = operation.revertRecord
        let outcome: FileOperationOutcome
        do {
            try FilePreflight.prepare(operation, context: context)
            try perform(operation)
            outcome = .completed
        } catch is FileOperationCancelled {
            outcome = .cancelled
        } catch is FileOperationStopped {
            outcome = .stopped
        } catch {
            let url = operation.sourceURLs.first ?? URL(fileURLWithPath: "/")
            failures.append(.classify(error, url: url))
            outcome = .completed
        }
        context.setCurrentItem(nil)
        let final = context.currentProgress
        if final.totalItems == nil {
            // 준비 도중 취소되었다.
            context.setTotals(items: final.completedItems, bytes: final.completedBytes)
        } else {
            context.flushProgress()
        }
        var result = FileOperationResult(
            id: id,
            operation: operation,
            outcome: outcome,
            // 폴더 URL 끝의 "/"를 디스크 상태에 맞춘다(목록이 만드는 URL과 같게 해 선택에 쓰기 쉽게).
            resultURLs: resultURLs.map { URL(fileURLWithPath: $0.path) },
            failures: failures + leftOut,
            record: FileOperationRecord(kind: operation.kind, effects: effects, identities: identities),
            progress: context.currentProgress,
            unreverted: unreverted,
            retry: retryPlan(for: operation),
            completedMoveSources: completedMoveSources
        )
        result.affectedFolderKeys = Set(result.affectedFolders.map(FolderKey.of))
        return result
    }

    private func perform(_ operation: FileOperation) throws {
        switch operation {
        case .copy(let urls, let folder):
            try performTransfer(urls, into: folder, mode: .copy)
        case .copyEach(let copies):
            try performPlannedCopies(copies)
        case .move(let urls, let folder):
            try performTransfer(urls, into: folder, mode: .move)
        case .duplicate(let urls):
            try performDuplicate(urls)
        case .batchRename(let changes):
            try performBatchRename(changes)
        case .group(let urls, let folder, let name):
            try performGroup(urls, in: folder, name: name)
        case .newFile(let folder, let name, let template):
            try performNewFile(in: folder, name: name, template: template)
        case .extract(let archive, let folder, let newFolder):
            try performExtraction(archive, in: folder, newFolder: newFolder)
        case .deleteTrash(let entries):
            try performPermanentDeletion(entries)
        case .rename(let url, let name):
            try performRename(url, to: name)
        case .newFolder(let folder, let name):
            try performNewFolder(in: folder, name: name)
        case .makeAlias(let urls, let folder):
            try performMakeAlias(urls, in: folder)
        case .compress(let urls):
            try performCompress(urls)
        case .moveToTrash(let urls):
            try performTrash(urls)
        case .restoreFromTrash(let items):
            try performRestore(items)
        case .revert(let record):
            try performRevert(record)
        }
    }

    // MARK: - 공통

    /// 항목마다 `body`를 부른다. 취소·중단은 그대로 던지고, 그 밖의 실패는 기록하고 계속한다.
    func forEachItem<Item>(_ items: [Item], url: (Item) -> URL, _ body: (Item) throws -> Void) throws {
        for item in items {
            try context.checkpoint()
            context.setCurrentItem(url(item))
            let before = failures.count
            defer {
                if failures.count > before { failedSources.append(url(item)) }
            }
            do {
                try body(item)
            } catch let error as FileOperationCancelled {
                throw error
            } catch let error as FileOperationStopped {
                throw error
            } catch {
                failures.append(.classify(error, url: url(item)))
            }
        }
    }

    func forEachURL(_ urls: [URL], _ body: (URL) throws -> Void) throws {
        try forEachItem(urls, url: { $0 }, body)
    }

    func requireExists(_ url: URL) throws {
        try context.retry?.check(url)
        guard FileSystemPrimitives.exists(url) else { throw FileOperationError(.notFound, url: url) }
    }

    /// 실행 취소가 치우거나 꺼내려는 `url`의 항목이 `effect`로 엔진이 놓은 바로 그 항목인지.
    /// 다른 항목으로 바뀌었으면 엔진의 항목은 찾을 수 없는 것으로 실패한다(남의 항목은 건드리지 않는다).
    func requireOwnItem(_ url: URL, placedBy effect: FileEffect) throws {
        try requireExists(url)
        guard FileIdentityLedger.shared.matches(effect, placedAt: url) else {
            throw FileOperationError(.notFound, url: url)
        }
    }

    /// 효과를 남긴다. 엔진이 놓은 항목은 정체를 기억해 두어 실행 취소가 남의 항목을 건드리지 않게 한다.
    func record(_ effect: FileEffect) {
        effects.append(effect)
        if context.kind == .move {
            switch effect {
            case .moved(let source, _), .removedEmptyFolder(let source): completedMoveSources.append(source)
            default: break
            }
        }
        identities.append(effect.placedURL.flatMap(FileItemIdentity.init))
        if case .trashed(_, let trashURL) = effect {
            // 실행 취소 기록 없이 직접 되돌려 놓는 명령도 지원한다.
            FileIdentityLedger.shared.remember(effect, placedAt: trashURL)
        }
    }

    /// 휴지통으로 보내고 효과를 남긴다.
    func trash(_ url: URL) throws {
        if context.tuning.trashUnavailable { throw CocoaError(.featureUnsupported) }
        var resulting: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resulting)
        record(.trashed(original: url, trashURL: (resulting as URL?) ?? url))
    }

    /// 대치되는 항목을 휴지통으로 치운다. 휴지통이 없는 위치면 대치 동의와 별도로 영구 삭제해도 되는지 묻는다.
    /// - Parameter expected: 대치하기로 할 때 본 항목. 그 뒤로 바뀌었으면(폴더면 안의 파일까지 본다) 치우지 않고 중단한다.
    func displace(_ url: URL, expecting expected: ItemSignature? = nil) throws {
        guard FileSystemPrimitives.exists(url) else { throw FileOperationError(.notFound, url: url) }
        if let expected, try ItemSignature.now(at: url, checkpoint: context.checkpoint) != expected {
            throw FileOperationError(.itemChanged, url: url)
        }
        do {
            try trash(url)
        } catch let error as CocoaError where error.code == .featureUnsupported {
            try confirmDeletionByReplacing(url)
            try fileManager.removeItem(at: url)
            record(.deletedPermanently(url))
        }
    }

    /// 묻는 사이 저장한 파일까지 지우지 않게, 답을 받은 뒤 바뀐 것이 없는지 다시 본다.
    private func confirmDeletionByReplacing(_ url: URL) throws {
        let chosen = chosenReplacements.flatMap { $0.contains(url) ? $0 : nil }
        if chosen?.isDeletionAllowed == true { return }
        let asked = try TransferVersion.tree(url, checkpoint: context.checkpoint)
        try context.confirm(chosen?.warning ?? .permanentDeletion(url))
        if chosen != nil { chosenReplacements?.isDeletionAllowed = true }
        guard try TransferVersion.tree(url, checkpoint: context.checkpoint) == asked else {
            throw FileOperationError(.itemChanged, url: url)
        }
    }

    /// 실패·취소 뒤 임시 항목을 치운다. 안에 잠긴 항목이나 쓰기 금지 폴더가 있어도 남기지 않는다.
    func discardTemporary(_ url: URL) {
        FileSystemPrimitives.removeTemporaryTree(url)
    }
}
