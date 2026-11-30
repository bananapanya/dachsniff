import Foundation

/// 작업 하나를 호출한 스레드에서 끝까지 실행한다. 큐가 백그라운드 스레드에서 부른다.
/// 일어난 효과를 순서대로 모아 실행 취소 기록을 만든다. 한 항목의 실패는 기록하고 다음 항목으로 넘어간다.
final class FileOperationEngine {
    let context: FileOperationContext
    /// 스레드마다 따로 쓰기 위해 공유 인스턴스(`default`)를 쓰지 않는다.
    let fileManager = FileManager()
    var effects: [FileEffect] = []
    var failures: [FileOperationError] = []
    var resultURLs: [URL] = []
    var unreverted: [FileEffect] = []

    init(context: FileOperationContext) {
        self.context = context
    }

    func run(_ operation: FileOperation, id: FileOperationID) -> FileOperationResult {
        startPreflight(for: operation)
        let outcome: FileOperationOutcome
        do {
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
            // 미리 세기보다 먼저 끝났다. 한 일을 전체로 본다.
            context.setTotals(items: final.completedItems, bytes: final.completedBytes)
        } else {
            context.flushProgress()
        }
        return FileOperationResult(
            id: id,
            operation: operation,
            outcome: outcome,
            // 폴더 URL 끝의 "/"를 디스크 상태에 맞춘다(목록이 만드는 URL과 같게 해 선택에 쓰기 쉽게).
            resultURLs: resultURLs.map { URL(fileURLWithPath: $0.path) },
            failures: failures,
            record: FileOperationRecord(kind: operation.kind, effects: effects),
            progress: context.currentProgress,
            unreverted: unreverted
        )
    }

    private func perform(_ operation: FileOperation) throws {
        switch operation {
        case .copy(let urls, let folder):
            try performTransfer(urls, into: folder, mode: .copy)
        case .move(let urls, let folder):
            try performTransfer(urls, into: folder, mode: .move)
        case .duplicate(let urls):
            try performDuplicate(urls)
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
        switch effect {
        case .created(let url), .createdEmptyFolder(let url), .restored(let url, _):
            FileIdentityLedger.shared.remember(effect, placedAt: url)
        case .trashed(_, let trashURL):
            FileIdentityLedger.shared.remember(effect, placedAt: trashURL)
        case .moved, .removedEmptyFolder, .deletedPermanently:
            break
        }
    }

    /// 휴지통으로 보내고 효과를 남긴다.
    func trash(_ url: URL) throws {
        var resulting: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resulting)
        record(.trashed(original: url, trashURL: (resulting as URL?) ?? url))
    }

    /// 대치할 때 기존 항목을 치운다. 휴지통이 없는 볼륨이면 Finder처럼 영구 삭제한다.
    func displace(_ url: URL) throws {
        do {
            try trash(url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFeatureUnsupportedError {
            try fileManager.removeItem(at: url)
            record(.deletedPermanently(url))
        }
    }

    /// 실패·취소 뒤 임시 항목을 치운다. 안에 잠긴 항목이나 쓰기 금지 폴더가 있어도 남기지 않는다.
    func discardTemporary(_ url: URL) {
        FileSystemPrimitives.removeTemporaryTree(url)
    }

    private func startPreflight(for operation: FileOperation) {
        if let totals = FilePreflight.immediateTotals(for: operation) {
            context.setTotals(items: totals.items, bytes: totals.bytes)
            return
        }
        let context = context
        DispatchQueue.global(qos: .utility).async {
            let totals = FilePreflight.totals(for: operation, tuning: context.tuning) { context.isCancelled }
            guard !context.isCancelled else { return }
            context.setTotals(items: totals.items, bytes: totals.bytes)
        }
    }
}
