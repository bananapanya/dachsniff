import Foundation

/// 복사·이동·복제.
extension FileOperationEngine {
    enum TransferMode {
        case copy, move
    }

    func performTransfer(_ sources: [URL], into folder: URL, mode: TransferMode) throws {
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
            if FileSystemPrimitives.sameItem(source.deletingLastPathComponent(), folder) {
                switch mode {
                case .copy:
                    if let url = try transfer(source, into: folder, mode: .copy, name: duplicateName(of: source)) {
                        resultURLs.append(url)
                    }
                case .move:
                    context.addCompleted(items: 1)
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

        if FileSystemPrimitives.exists(destination) {
            let conflict = FileConflict(kind: context.kind, source: source, existing: destination)
            switch try context.resolve(conflict) {
            case .skip:
                countSkipped(source, into: folder, mode: mode)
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
            effects.append(.created(destination))
        case .move:
            try moveItem(source, to: destination, replacing: replacing)
        }
        return destination
    }

    /// 임시 이름으로 복사한 뒤 최종 이름으로 바꾼다. 취소·실패하면 대상 자리에 아무것도 남기지 않는다.
    func copyItem(_ source: URL, to destination: URL, replacing: URL?) throws {
        let temporary = FileSystemPrimitives.temporarySibling(for: destination)
        try FileCopier(context: context).copy(source, to: temporary)
        do {
            try context.checkpoint()
            if let replacing { try displace(replacing) }
            try FileSystemPrimitives.renameExclusivePreservingLock(temporary, to: destination)
        } catch {
            discardTemporary(temporary)
            throw error
        }
    }

    /// 같은 볼륨이면 이름 바꾸기, 아니면 복사 후 원본 삭제.
    func moveItem(_ source: URL, to destination: URL, replacing: URL?) throws {
        let folder = destination.deletingLastPathComponent()
        let sameVolume = !context.tuning.forcesCrossVolumeMoves && FileSystemPrimitives.sameVolume(source, folder)
        if sameVolume {
            if let replacing { try displace(replacing) }
            do {
                try FileSystemPrimitives.renameExclusivePreservingLock(source, to: destination)
                effects.append(.moved(from: source, to: destination))
                context.addCompleted(items: 1)
                return
            } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EXDEV) {
                // 같은 볼륨처럼 보이지만(펌웨어 링크 등) 이름 바꾸기가 안 되면 복사로 넘어간다.
            }
        }
        try copyItem(source, to: destination, replacing: sameVolume ? nil : replacing)
        do {
            try fileManager.removeItem(at: source)
            effects.append(.moved(from: source, to: destination))
        } catch {
            // 사본은 남았지만 원본을 지우지 못했다. 실행 취소는 사본만 치운다.
            effects.append(.created(destination))
            throw error
        }
    }

    // MARK: - 병합

    /// 폴더 안의 항목을 기존 폴더로 하나씩 옮기거나 복사한다. 안에서 겹치면 다시 묻는다.
    /// 이동이면 다 옮긴 뒤 빈 원본 폴더를 지운다.
    private func merge(_ source: URL, into existing: URL, mode: TransferMode) throws -> URL {
        let children = try fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        context.addCompleted(items: 1)
        for child in children {
            try context.checkpoint()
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
            do {
                try fileManager.removeItem(at: source)
                effects.append(.removedEmptyFolder(source))
            } catch {
                failures.append(.classify(error, url: source))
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
    private func countSkipped(_ source: URL, into folder: URL, mode: TransferMode) {
        let instant = mode == .move && !context.tuning.forcesCrossVolumeMoves
            && FileSystemPrimitives.sameVolume(source, folder)
        let totals = instant ? FilePreflight.Totals(items: 1) : FilePreflight.measure(source)
        context.addCompleted(items: totals.items, bytes: totals.bytes)
    }
}
