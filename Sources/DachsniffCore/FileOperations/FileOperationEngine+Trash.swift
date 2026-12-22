import Foundation

/// 휴지통, 되돌려 놓기, 실행 취소·복귀.
extension FileOperationEngine {
    func performTrash(_ sources: [URL]) throws {
        // 휴지통이 없는 위치의 항목은 모아 두었다가, 나머지를 휴지통으로 보낸 뒤 한 번만 묻고 지운다.
        var remaining: [(url: URL, identity: FileItemIdentity)] = []
        try forEachSource(sources, into: nil, mode: .move) { source in
            try requireExists(source)
            let identity = FileItemIdentity(source)
            do {
                try trash(source)
                context.addCompleted(items: 1)
            } catch let error as CocoaError where error.code == .featureUnsupported && context.confirmation != nil {
                guard let identity else { throw FileOperationError(.notFound, url: source) }
                remaining.append((source, identity))
            }
        }
        guard !remaining.isEmpty else { return }
        try context.confirm(.deletionWithoutTrash(remaining.map(\.url)))
        try forEachItem(remaining, url: \.url) { item in
            // 묻는 사이 다른 항목으로 바뀌었으면 지우지 않는다.
            guard FileItemIdentity(item.url) == item.identity else { throw FileOperationError(.itemChanged, url: item.url) }
            try fileManager.removeItem(at: item.url)
            record(.deletedPermanently(item.url))
            context.addCompleted(items: 1)
        }
    }

    func performRestore(_ items: [TrashedItem]) throws {
        try forEachItem(items, url: \.originalURL) { item in
            if let entry = item.entry {
                try entry.validate()
            } else {
                try requireOwnItem(item.trashURL, placedBy: .trashed(original: item.originalURL, trashURL: item.trashURL))
            }
            try restore(item)
            resultURLs.append(item.originalURL)
            context.addCompleted(items: 1)
        }
    }

    /// 휴지통의 항목을 원래 자리로. 원래 자리가 차 있거나 원래 폴더가 사라졌으면 실패한다.
    /// 엔진이 휴지통으로 보낸 항목이면, 그 휴지통 이름에 지금 있는 것이 바로 그 항목일 때만 꺼낸다.
    private func restore(_ item: TrashedItem) throws {
        guard !FileSystemPrimitives.exists(item.originalURL) else {
            throw FileOperationError(.alreadyExists, url: item.originalURL)
        }
        let folder = item.originalURL.deletingLastPathComponent()
        guard FileSystemPrimitives.exists(folder) else { throw FileOperationError(.notFound, url: folder) }
        do {
            try FileSystemPrimitives.renameExclusivePreservingLock(item.trashURL, to: item.originalURL)
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EXDEV) {
            try fileManager.moveItem(at: item.trashURL, to: item.originalURL)
        }
        record(.restored(original: item.originalURL, fromTrash: item.trashURL))
    }

    /// 기록의 효과를 뒤에서부터 되돌린다. 되돌린 효과마다 새 효과가 남으므로 결과 기록으로 다시 되돌릴 수 있다.
    /// 실패하거나 취소로 남은 효과는 `unreverted`에 원래 순서대로 모은다.
    func performRevert(_ record: FileOperationRecord) throws {
        let ordered = Array(record.effects.reversed())
        let displaced = displacedItems(in: ordered)
        var leftover: [Int] = []
        defer {
            unreverted = leftover.isEmpty ? nil : record.remainder(reversedIndices: leftover)
            resultURLs = effects.compactMap(\.resultingURL).filter { FileSystemPrimitives.exists($0) }
        }
        for (index, effect) in ordered.enumerated() {
            do {
                try context.checkpoint()
                context.setCurrentItem(effect.primaryURL)
                try requireDisplacedItemRestorable(before: effect, at: index, displaced: displaced, in: ordered, record: record)
                if let placed = effect.placedURL, !record.matches(placed, reversedIndex: index) {
                    if case .moved = effect, FileSystemPrimitives.exists(placed) {
                        throw FileOperationError(.itemChanged, url: placed)
                    }
                    throw FileOperationError(.notFound, url: placed)
                }
                try revert(effect)
            } catch let error as FileOperationCancelled {
                leftover.append(contentsOf: index..<ordered.count)
                throw error
            } catch {
                leftover.append(index)
                failures.append(.classify(error, url: effect.primaryURL))
            }
            context.addCompleted(items: 1)
        }
    }

    /// 대치로 밀려나 휴지통에 간 항목: 원래 경로 → `ordered` 안의 위치(되돌리는 순서).
    private func displacedItems(in ordered: [FileEffect]) -> [String: Int] {
        var result: [String: Int] = [:]
        for (index, effect) in ordered.enumerated() {
            if case .trashed(let original, _) = effect, result[original.standardizedFileURL.path] == nil {
                result[original.standardizedFileURL.path] = index
            }
        }
        return result
    }

    /// 자리를 비우는 되돌리기(새 항목을 휴지통으로, 옮긴 항목을 되돌려 옮김) 뒤에 같은 자리로 밀려났던 항목을
    /// 휴지통에서 되돌려야 한다면, 그 항목을 되돌릴 수 있는지 먼저 본다. 되돌릴 수 없으면(휴지통을 비웠다)
    /// 지금 항목도 그대로 둔다. 둘 다 치워 자리가 비는 일이 없게 하기 위해서다.
    private func requireDisplacedItemRestorable(
        before effect: FileEffect,
        at index: Int,
        displaced: [String: Int],
        in ordered: [FileEffect],
        record: FileOperationRecord
    ) throws {
        let vacated: URL
        switch effect {
        case .created(let url), .restored(let url, _): vacated = url
        case .moved(_, let to): vacated = to
        default: return
        }
        guard let later = displaced[vacated.standardizedFileURL.path], later > index,
              case .trashed(_, let trashURL) = ordered[later] else { return }
        guard record.matches(trashURL, reversedIndex: later) else {
            throw FileOperationError(.notFound, url: trashURL)
        }
    }

    private func revert(_ effect: FileEffect) throws {
        switch effect {
        case .created(let url):
            try trash(url)
        case .moved(let from, let to):
            try requireExists(to)
            if isCaseOnlyRename(from: from, to: to) {
                // 대소문자를 구분하지 않는 볼륨에서는 원래 이름이 지금 항목 자신을 가리킨다.
                try FileSystemPrimitives.renameReplacing(to, to: from)
                record(.moved(from: to, to: from))
                return
            }
            guard !FileSystemPrimitives.exists(from) else { throw FileOperationError(.alreadyExists, url: from) }
            let folder = from.deletingLastPathComponent()
            guard FileSystemPrimitives.exists(folder) else { throw FileOperationError(.notFound, url: folder) }
            try moveItem(to, to: from, replacing: nil)
        case .trashed(let original, let trashURL):
            try restore(TrashedItem(trashURL: trashURL, originalURL: original))
        case .restored(let original, _):
            try trash(original)
        case .removedEmptyFolder(let url):
            guard !FileSystemPrimitives.exists(url) else { throw FileOperationError(.alreadyExists, url: url) }
            try AttributeFile.requireNoneOverwritten(byPlacing: url)
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
            record(.createdEmptyFolder(url))
        case .createdEmptyFolder(let url):
            try requireExists(url)
            // 그 사이 파일이 들어왔으면 재귀 삭제하지 않고 실패한다.
            try FileSystemPrimitives.removeEmptyFolder(url)
            record(.removedEmptyFolder(url))
        case .deletedPermanently:
            // 되돌릴 수 없다. 조용히 넘어간다.
            break
        }
    }

    /// 같은 폴더에서 대소문자만 다른 이름으로 바꾼 것이고, 두 이름이 같은 항목을 가리키는지.
    private func isCaseOnlyRename(from: URL, to: URL) -> Bool {
        from.deletingLastPathComponent().standardizedFileURL.path == to.deletingLastPathComponent().standardizedFileURL.path
            && from.lastPathComponent != to.lastPathComponent
            && from.lastPathComponent.caseInsensitiveCompare(to.lastPathComponent) == .orderedSame
            && FileSystemPrimitives.sameItem(from, to)
    }
}
