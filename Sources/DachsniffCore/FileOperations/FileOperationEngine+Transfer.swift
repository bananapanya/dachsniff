import Foundation

/// 복사·이동·복제.
extension FileOperationEngine {
    enum TransferMode {
        case copy, move
    }

    func performTransfer(_ sources: [URL], into folder: URL, mode: TransferMode) throws {
        try context.retry?.check(folder)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw FileOperationError(.notFound, url: folder)
        }
        try forEachURL(sources) { source in
            try requireExists(source)
            if FileSystemPrimitives.isSameOrDescendant(folder, of: source) {
                throw FileOperationError(.destinationInsideSource, url: source)
            }
            // 원본이 이미 그 폴더에 있다: 복사는 "복사본"을 만들고, 이동은 아무것도 하지 않는다.
            // 대상이 원본 폴더를 가리키는 심볼릭 링크여도 같은 폴더다(아니면 원본이 자기 자신과 충돌해 대치로 휴지통에 간다).
            if FileSystemPrimitives.sameFolder(source.deletingLastPathComponent(), folder) {
                switch mode {
                case .copy:
                    if let url = try transfer(source, into: folder, mode: .copy, name: duplicateName(of: source)) {
                        resultURLs.append(url)
                    }
                case .move:
                    context.addCompleted(items: 1)
                    completedMoveSources.append(source)
                    resultURLs.append(source)
                }
                return
            }
            if let url = try transfer(source, into: folder, mode: mode) {
                resultURLs.append(url)
            }
        }
    }

    func performDuplicate(_ sources: [URL]) throws {
        try forEachURL(sources) { source in
            try requireExists(source)
            let folder = source.deletingLastPathComponent()
            if let url = try transfer(source, into: folder, mode: .copy, name: duplicateName(of: source)) {
                resultURLs.append(url)
            }
        }
    }

    // MARK: - 항목 하나

    /// `source`를 `folder` 안으로 옮기거나 복사한다. 건너뛰면 nil, 아니면 최종 위치.
    func transfer(_ source: URL, into folder: URL, mode: TransferMode, name: String? = nil) throws -> URL? {
        var destination = folder.appendingPathComponent(name ?? source.lastPathComponent)
        var replacing: URL?
        if let retry = context.retry {
            try retry.check(source)
            if let children = retry.children[source.path] {
                try retry.check(destination)
                guard FileSystemPrimitives.isDirectory(source), FileSystemPrimitives.isDirectory(destination) else {
                    throw FileOperationError(.notFound, url: destination)
                }
                return try merge(source, into: destination, mode: mode, only: children)
            }
        }

        if FileSystemPrimitives.exists(destination) {
            let conflict = FileConflict(kind: context.kind, source: source, existing: destination)
            switch try context.resolve(conflict) {
            case .skip:
                try countSkipped(source, into: folder, mode: mode)
                return nil
            case .stop:
                throw FileOperationStopped()
            case .keepBoth:
                let newName = FinderNaming.keepBothName(
                    for: destination.lastPathComponent,
                    hasExtension: FinderNaming.hasExtension(source),
                    isTaken: FinderNaming.takenChecker(in: folder)
                )
                destination = folder.appendingPathComponent(newName)
            case .replace:
                guard conflict.canReplace else {
                    throw FileOperationError(.replacingAncestor, url: destination)
                }
                replacing = destination
            case .merge:
                return try merge(source, into: destination, mode: mode)
            }
        }

        switch mode {
        case .copy:
            try copyItem(source, to: destination, replacing: replacing)
            record(.created(destination))
        case .move:
            try moveItem(source, to: destination, replacing: replacing)
        }
        return destination
    }

    /// 임시 이름으로 복사한 뒤 최종 이름으로 바꾼다. 취소·실패하면 대상 자리에 아무것도 남기지 않는다.
    func copyItem(_ source: URL, to destination: URL, replacing: URL?) throws {
        let original = TransferVersion(source)
        let existing = replacing.flatMap(TransferVersion.init)
        let temporary = FileSystemPrimitives.temporarySibling(for: destination)
        try FileCopier(context: context).copy(source, to: temporary)
        do {
            try context.checkpoint()
            // 일시 정지 중 원본이 바뀌면 불완전한 사본을 확정하거나 이동 원본을 지우지 않는다.
            guard let original, original == TransferVersion(source) else {
                throw FileOperationError(.itemChanged, url: source)
            }
            if let replacing {
                guard let existing, existing == TransferVersion(replacing) else {
                    throw FileOperationError(.itemChanged, url: replacing)
                }
                try displace(replacing)
            }
            try FileSystemPrimitives.renameExclusivePreservingLock(temporary, to: destination)
        } catch {
            discardTemporary(temporary)
            throw error
        }
    }

    /// 같은 볼륨이면 이름 바꾸기, 아니면 복사 후 원본 삭제.
    func moveItem(_ source: URL, to destination: URL, replacing: URL?) throws {
        let folder = destination.deletingLastPathComponent()
        if !context.tuning.forcesCrossVolumeMoves, FileSystemPrimitives.sameVolume(source, folder) {
            do {
                try renameIntoPlace(source, to: destination, replacing: replacing)
                record(.moved(from: source, to: destination))
                context.addCompleted(items: 1)
                return
            } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EXDEV) {
                // 같은 볼륨처럼 보이지만(펌웨어 링크 등) 이름 바꾸기가 안 되면 복사로 넘어간다. 아직 바뀐 것은 없다.
            }
        }
        let copied = TransferVersion.tree(source)
        try copyItem(source, to: destination, replacing: replacing)
        try removeMovedSource(source, copiedTo: destination, expecting: copied)
    }

    /// 같은 볼륨 안에서 이름을 바꿔 옮긴다. 대치할 때는 원본을 먼저 대상 폴더의 숨김 임시 이름으로 옮겨 둔 뒤
    /// 기존 항목을 치운다. 원본을 옮길 수 없으면(원본 폴더가 쓰기 금지 등) 기존 항목을 치우지 않고 실패한다.
    private func renameIntoPlace(_ source: URL, to destination: URL, replacing: URL?) throws {
        guard let replacing else {
            try FileSystemPrimitives.renameExclusivePreservingLock(source, to: destination)
            return
        }
        let staged = FileSystemPrimitives.temporarySibling(for: destination)
        try FileSystemPrimitives.renameExclusivePreservingLock(source, to: staged)
        do {
            try displace(replacing)
            try FileSystemPrimitives.renameExclusivePreservingLock(staged, to: destination)
        } catch {
            // 원본을 제자리로 돌린다. 이미 치운 기존 항목은 효과로 남아 실행 취소로 되돌릴 수 있다.
            try? FileSystemPrimitives.renameExclusivePreservingLock(staged, to: source)
            throw error
        }
    }

    /// 다른 볼륨으로 복사를 마친 원본을 지운다. 지우다 말면 원본은 반쯤 비고 사본만 온전하므로,
    /// 먼저 원본을 같은 폴더의 숨김 이름으로 옮겨(원자적) 지울 수 있는 자리인지 확인한다.
    /// - 복사하는 동안 안쪽이 바뀌었거나 끝까지 지울 수 없는 항목이 있으면 지우지 않고 원본을 그대로 둔다.
    /// - 옮길 수 없으면(상위 폴더 쓰기 금지, 잠김) 원본은 그대로다. 사본만 생긴 것이라 실행 취소는 사본을 치운다.
    /// - 지우다 실패하면(안에 지울 수 없는 항목) 남은 원본을 제 이름으로 돌려놓고 효과를 남기지 않는다.
    ///   실행 취소가 유일한 온전한 사본을 휴지통으로 보내지 않게 하기 위해서다.
    private func removeMovedSource(_ source: URL, copiedTo destination: URL, expecting copied: [String: TransferVersion]) throws {
        let aside = FileSystemPrimitives.temporarySibling(for: source)
        do {
            try FileSystemPrimitives.renameExclusive(source, to: aside)
        } catch {
            record(.created(destination))
            throw error
        }
        let problem: FileOperationError.Kind? = TransferVersion.tree(aside) != copied ? .itemChanged
            : FileSystemPrimitives.isRemovableTree(aside) ? nil : .permissionDenied
        if let problem {
            record(.created(destination))
            // 그 사이 같은 이름이 생겨 제자리로 못 돌리면 남아 있는 위치를 알린다.
            let restored = (try? FileSystemPrimitives.renameExclusive(aside, to: source)) != nil
            throw FileOperationError(problem, url: restored ? source : aside)
        }
        do {
            try fileManager.removeItem(at: aside)
        } catch {
            if FileSystemPrimitives.exists(aside) {
                try? FileSystemPrimitives.renameExclusive(aside, to: source)
            }
            throw error
        }
        record(.moved(from: source, to: destination))
    }

    // MARK: - 병합

    /// 폴더 안의 항목을 기존 폴더로 하나씩 옮기거나 복사한다. 안에서 겹치면 다시 묻는다.
    /// 이동이면 다 옮긴 뒤 빈 원본 폴더를 지운다.
    private func merge(_ source: URL, into existing: URL, mode: TransferMode, only: [URL]? = nil) throws -> URL {
        let children = try only ?? fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        let initialFailures = failures.count
        var failedChildren: [URL] = []
        defer {
            if failures.count > initialFailures {
                retrySelection.children[source.path] = failedChildren
                retrySelection.remember(source)
                retrySelection.remember(existing)
            }
        }
        context.addCompleted(items: 1)
        for child in children {
            try context.checkpoint()
            let before = failures.count
            defer {
                if failures.count > before {
                    failedChildren.append(child)
                    retrySelection.remember(child)
                }
            }
            context.setCurrentItem(child)
            // Finder처럼 .DS_Store 충돌은 묻지 않는다. 대상 쪽 것을 그대로 둔다.
            if child.lastPathComponent == ".DS_Store",
               FileSystemPrimitives.exists(existing.appendingPathComponent(child.lastPathComponent)) {
                if mode == .move { try? fileManager.removeItem(at: child) }
                continue
            }
            do {
                _ = try transfer(child, into: existing, mode: mode)
            } catch let error as FileOperationCancelled {
                throw error
            } catch let error as FileOperationStopped {
                throw error
            } catch {
                failures.append(.classify(error, url: child))
            }
        }
        if mode == .move, (try? fileManager.contentsOfDirectory(atPath: source.path))?.isEmpty == true {
            // 비었는지 본 뒤에 다른 앱이 파일을 넣어도 재귀 삭제하지 않는다.
            if rmdir(source.path) == 0 {
                record(.removedEmptyFolder(source))
            } else if errno != ENOTEMPTY {
                failures.append(.classify(FileSystemPrimitives.posixError(errno, url: source), url: source))
            }
        }
        return existing
    }

    // MARK: - 도우미

    func duplicateName(of source: URL) -> String {
        FinderNaming.duplicateName(
            for: source.lastPathComponent,
            hasExtension: FinderNaming.hasExtension(source),
            isTaken: FinderNaming.takenChecker(in: source.deletingLastPathComponent())
        )
    }

    /// 건너뛴 항목도 진행률에서는 끝난 것으로 센다.
    private func countSkipped(_ source: URL, into folder: URL, mode: TransferMode) throws {
        let instant = mode == .move && !context.tuning.forcesCrossVolumeMoves
            && FileSystemPrimitives.sameVolume(source, folder)
        let totals = try instant ? FilePreflight.Totals(items: 1) : FilePreflight.measure(source, checkpoint: context.checkpoint)
        context.addCompleted(items: totals.items, bytes: totals.bytes)
    }
}

/// 경로가 같은 다른 파일과, 같은 파일의 내용 변경을 모두 검사한다. 심볼릭 링크는 따라가지 않는다.
private struct TransferVersion: Equatable {
    let device: dev_t
    let inode: ino_t
    let size: off_t
    let seconds: Int
    let nanoseconds: Int

    /// 항목 자신("")과 그 아래 전체. 키는 `url` 기준의 상대 경로다.
    static func tree(_ url: URL) -> [String: TransferVersion] {
        var result: [String: TransferVersion] = [:]
        result[""] = TransferVersion(url)
        guard FileSystemPrimitives.isDirectory(url) else { return result }
        for case let path as String in FileManager().enumerator(atPath: url.path) ?? .init() {
            result[path] = TransferVersion(url.appendingPathComponent(path))
        }
        return result
    }

    init?(_ url: URL) {
        guard let info = FileSystemPrimitives.lstatInfo(url) else { return nil }
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }
}
