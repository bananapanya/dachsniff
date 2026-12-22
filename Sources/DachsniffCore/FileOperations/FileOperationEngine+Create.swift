import Foundation

/// 이름 변경, 새 폴더, 가상본, 압축.
extension FileOperationEngine {
    func performRename(_ url: URL, to newName: String) throws {
        try requireExists(url)
        switch RenameValidator.validate(newName, for: url) {
        case .unchanged:
            resultURLs.append(url)
        case .invalid(let problem):
            throw FileOperationError(.invalidName(problem), url: url)
        case .valid(let name, _):
            let destination = url.deletingLastPathComponent().appendingPathComponent(name)
            if FileSystemPrimitives.exists(destination) {
                // 검증 중 같은 이름이 생겨도 원본과 다른 항목은 대치하지 않는다.
                guard FileSystemPrimitives.sameItem(url, destination),
                      url.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame else {
                    throw FileOperationError(.alreadyExists, url: destination)
                }
                try AttributeFile.requireReturnable(url)
                try FileSystemPrimitives.renameReplacing(url, to: destination)
            } else {
                try FileSystemPrimitives.renameExclusivePreservingLock(url, to: destination)
            }
            record(.moved(from: url, to: destination))
            resultURLs.append(destination)
        }
        context.addCompleted(items: 1)
    }

    func performNewFolder(in folder: URL, name: String?, emptyOnly: Bool = false) throws {
        try context.retry?.check(folder)
        let isTaken = FinderNaming.takenChecker(in: folder)
        let finalName: String
        if let name {
            guard !name.isEmpty else { throw FileOperationError(.invalidName(.empty), url: folder) }
            if case .invalid(let problem) = RenameValidator.validate(
                name, currentName: "", hasExtension: false, isTaken: isTaken
            ) {
                throw FileOperationError(.invalidName(problem), url: folder.appendingPathComponent(name))
            }
            finalName = name
        } else {
            finalName = FinderNaming.newFolderName(isTaken: isTaken)
        }
        let url = folder.appendingPathComponent(finalName, isDirectory: true)
        do {
            try AttributeFile.requireNoneOverwritten(byPlacing: url)
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            throw FileOperationError.classify(error, url: url)
        }
        record(emptyOnly ? .createdEmptyFolder(url) : .created(url))
        resultURLs.append(url)
        context.addCompleted(items: 1)
    }

    /// 북마크 데이터를 담은 Finder 가상본 파일을 만든다(심볼릭 링크가 아니다).
    func performMakeAlias(_ sources: [URL], in folder: URL?) throws {
        try forEachURL(sources) { source in
            try requireExists(source)
            let target = folder ?? source.deletingLastPathComponent()
            let name = FinderNaming.aliasName(for: source.lastPathComponent, isTaken: FinderNaming.takenChecker(in: target))
            let destination = target.appendingPathComponent(name)
            let data = try source.bookmarkData(
                options: .suitableForBookmarkFile,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            let temporary = FileSystemPrimitives.temporarySibling(for: destination)
            do {
                try URL.writeBookmarkData(data, to: temporary)
                try FileSystemPrimitives.renameExclusive(temporary, to: destination)
            } catch {
                discardTemporary(temporary)
                throw error
            }
            record(.created(destination))
            resultURLs.append(destination)
            context.addCompleted(items: 1)
        }
    }

    /// Finder와 같은 방식(`ditto -c -k --sequesterRsrc`)으로 zip을 만든다.
    /// 여러 항목은 같은 볼륨의 임시 폴더에 복제해 모은 뒤 그 내용을 압축한다(APFS면 복제는 즉시 끝난다).
    func performCompress(_ sources: [URL]) throws {
        guard let first = sources.first else { return }
        let folder = first.deletingLastPathComponent()
        do {
            for source in sources { try requireExists(source) }
            let name = FinderNaming.archiveName(
                for: sources.map(\.lastPathComponent),
                isTaken: FinderNaming.takenChecker(in: folder)
            )
            let destination = folder.appendingPathComponent(name)
            let temporary = FileSystemPrimitives.temporarySibling(for: destination)
            var staging: URL?
            defer {
                if let staging { discardTemporary(staging) }
            }
            do {
                // `ditto`는 인자로 받은 링크를 따라간다. 링크 하나는 임시 폴더에 담아 링크째 압축한다.
                if sources.count == 1, !FileSystemPrimitives.isSymbolicLink(first) {
                    var arguments = ["-c", "-k", "--sequesterRsrc"]
                    if FileSystemPrimitives.isDirectory(first) { arguments.append("--keepParent") }
                    try runDitto(arguments + [first.path, temporary.path], for: first)
                } else {
                    let stage = try makeStaging(sources, near: folder)
                    staging = stage
                    try runDitto(["-c", "-k", "--sequesterRsrc", stage.path, temporary.path], for: first)
                }
                try context.checkpoint()
                try FileSystemPrimitives.renameExclusive(temporary, to: destination)
            } catch {
                discardTemporary(temporary)
                throw error
            }
            record(.created(destination))
            resultURLs.append(destination)
            context.addCompleted(items: sources.count)
        } catch let error as FileOperationCancelled {
            throw error
        } catch {
            failures.append(.classify(error, url: first))
        }
    }

    private func makeStaging(_ sources: [URL], near folder: URL) throws -> URL {
        let stage = try fileManager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: folder,
            create: true
        )
        // 준비 도중 취소되면 호출자는 아직 임시 폴더의 위치를 모른다.
        var prepared = false
        defer { if !prepared { discardTemporary(stage) } }
        for source in sources {
            try context.checkpoint()
            // 다른 폴더에서 온 같은 이름은 "이름 2"로 피한다.
            let name = FinderNaming.keepBothName(
                for: source.lastPathComponent,
                hasExtension: FinderNaming.hasExtension(source),
                isTaken: FinderNaming.takenChecker(in: stage)
            )
            let target = FileSystemPrimitives.exists(stage.appendingPathComponent(source.lastPathComponent))
                ? stage.appendingPathComponent(name)
                : stage.appendingPathComponent(source.lastPathComponent)
            try fileManager.copyItem(at: source, to: target)
        }
        prepared = true
        return stage
    }

    /// ditto를 돌리고 끝나기를 기다린다. 취소하면 프로세스를 끝낸다.
    private func runDitto(_ arguments: [String], for source: URL) throws {
        try runArchiveTool("/usr/bin/ditto", arguments: arguments, source: source)
    }

    /// `log`를 주면 도구의 표준 오류를 그 파일에 적는다.
    func runArchiveTool(_ path: String, arguments: [String], source: URL, log: FileHandle? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = log ?? FileHandle.nullDevice
        try process.run()
        while process.isRunning {
            if context.isCancelled {
                process.terminate()
                process.waitUntilExit()
                throw FileOperationCancelled()
            }
            usleep(20_000)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw FileOperationError(.archiveFailed, url: source)
        }
    }
}
