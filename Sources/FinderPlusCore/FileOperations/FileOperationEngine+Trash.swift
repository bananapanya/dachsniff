import Foundation

/// 휴지통, 되돌려 놓기, 실행 취소·복귀.
extension FileOperationEngine {
    func performTrash(_ sources: [URL]) throws {
        try forEachURL(sources) { source in
            try requireExists(source)
            try trash(source)
            context.addCompleted(items: 1)
        }
    }

    func performRestore(_ items: [TrashedItem]) throws {
        try forEachItem(items, url: \.originalURL) { item in
            try restore(item)
            resultURLs.append(item.originalURL)
            context.addCompleted(items: 1)
        }
    }

    /// 휴지통의 항목을 원래 자리로. 원래 자리가 차 있거나 원래 폴더가 사라졌으면 실패한다.
    private func restore(_ item: TrashedItem) throws {
        try requireExists(item.trashURL)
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
        effects.append(.restored(original: item.originalURL, fromTrash: item.trashURL))
    }

    /// 기록의 효과를 뒤에서부터 되돌린다. 되돌린 효과마다 새 효과가 남으므로 결과 기록으로 다시 되돌릴 수 있다.
    /// 실패하거나 취소로 남은 효과는 `unreverted`에 원래 순서대로 모은다.
    func performRevert(_ record: FileOperationRecord) throws {
        let ordered = Array(record.effects.reversed())
        var leftover: [Int] = []
        defer {
            unreverted = leftover.sorted(by: >).map { ordered[$0] }
            resultURLs = effects.compactMap(\.resultingURL).filter { FileSystemPrimitives.exists($0) }
        }
        for (index, effect) in ordered.enumerated() {
            do {
                try context.checkpoint()
                context.setCurrentItem(effect.primaryURL)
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

    private func revert(_ effect: FileEffect) throws {
        switch effect {
        case .created(let url):
            try requireExists(url)
            try trash(url)
        case .moved(let from, let to):
            try requireExists(to)
            guard !FileSystemPrimitives.exists(from) else { throw FileOperationError(.alreadyExists, url: from) }
            let folder = from.deletingLastPathComponent()
            guard FileSystemPrimitives.exists(folder) else { throw FileOperationError(.notFound, url: folder) }
            try moveItem(to, to: from, replacing: nil)
        case .trashed(let original, let trashURL):
            try restore(TrashedItem(trashURL: trashURL, originalURL: original))
        case .restored(let original, _):
            try requireExists(original)
            try trash(original)
        case .removedEmptyFolder(let url):
            guard !FileSystemPrimitives.exists(url) else { throw FileOperationError(.alreadyExists, url: url) }
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
            effects.append(.createdEmptyFolder(url))
        case .createdEmptyFolder(let url):
            try requireExists(url)
            guard (try fileManager.contentsOfDirectory(atPath: url.path)).isEmpty else {
                throw FileOperationError(.alreadyExists, url: url)
            }
            try fileManager.removeItem(at: url)
            effects.append(.removedEmptyFolder(url))
        case .deletedPermanently:
            // 되돌릴 수 없다. 조용히 넘어간다.
            break
        }
    }
}
