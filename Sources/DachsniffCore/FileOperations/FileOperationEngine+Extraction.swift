import Foundation

extension FileOperationEngine {
    /// 시스템 bsdtar의 경로·심볼릭 링크 검사를 유지한다. 풀기가 성공한 뒤에만 대상 폴더에 공개한다.
    func performExtraction(_ archive: URL, in folder: URL, newFolder: Bool) throws {
        try requireExists(archive)
        try context.retry?.check(folder)
        let staging = folder.appendingPathComponent(".dachsniff-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { discardTemporary(staging) }
        let contents = staging.appendingPathComponent("contents", isDirectory: true)
        try fileManager.createDirectory(at: contents, withIntermediateDirectories: false)
        do {
            try unpack(archive, to: contents, staging: staging)
        } catch let error as FileOperationError where error.kind == .archiveFailed {
            // 한국어 Windows에서 만든 zip은 이름이 UTF-8 표시 없는 CP949다.
            discardTemporary(contents)
            try fileManager.createDirectory(at: contents, withIntermediateDirectories: false)
            try unpack(archive, to: contents, staging: staging, options: ["--options", "hdrcharset=CP949"])
        }
        try context.checkpoint()
        try preserveQuarantine(from: archive, in: contents)
        let children = try fileManager.contentsOfDirectory(at: contents, includingPropertiesForKeys: nil)
        guard !children.isEmpty else { throw FileOperationError(.archiveFailed, url: archive) }

        func publish(_ url: URL, as proposed: String) throws {
            try context.checkpoint()
            let taken = FinderNaming.takenChecker(in: folder)
            let name = taken(proposed) ? FinderNaming.keepBothName(
                for: proposed, hasExtension: FinderNaming.hasExtension(url), isTaken: taken
            ) : proposed
            let destination = folder.appendingPathComponent(name)
            // 쓰기 금지 폴더는 상위 폴더를 바꿀 수 없다.
            try FileSystemPrimitives.withOwnerWrite(url) {
                try FileSystemPrimitives.renameExclusivePreservingLock(url, to: destination)
                return destination
            }
            record(.created(destination))
            resultURLs.append(destination)
        }

        if newFolder {
            let base = archive.deletingPathExtension().lastPathComponent
            try publish(contents, as: ["", ".", ".."].contains(base) ? "아카이브" : base)
        } else {
            for url in children { try publish(url, as: url.lastPathComponent) }
        }
        context.addCompleted(items: 1)
    }

    /// 태그 등 확장 속성까지 푼다. 대소문자를 구분하지 않는 볼륨에서는 `-k`가 이름이 겹친 파일을 말없이 건너뛰므로,
    /// 푼 이름을 받아 적어 겹치면 실패로 알린다.
    private func unpack(_ archive: URL, to contents: URL, staging: URL, options: [String] = []) throws {
        let list = staging.appendingPathComponent("names")
        try Data().write(to: list)
        let log = try FileHandle(forWritingTo: list)
        defer { try? log.close() }
        try runArchiveTool("/usr/bin/tar", arguments: options + [
            "-xvkf", archive.path, "--no-same-owner", "--no-same-permissions", "--mac-metadata", "-C", contents.path
        ], source: archive, log: log)
        let volume = try? contents.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        guard volume?.volumeSupportsCaseSensitiveNames != true else { return }
        var seen: [String: Substring] = [:]
        for line in String(decoding: try Data(contentsOf: list), as: UTF8.self).split(separator: "\n") {
            guard line.hasPrefix("x "), !line.hasSuffix("/") else { continue }
            if let other = seen.updateValue(line, forKey: line.lowercased()), other != line {
                throw FileOperationError(.archiveNamesCollide, url: archive)
            }
        }
    }

    /// 다운로드한 아카이브의 출처 표시를 새 파일에도 유지한다. 링크의 대상은 건드리지 않는다.
    private func preserveQuarantine(from archive: URL, in directory: URL) throws {
        let key = "com.apple.quarantine"
        guard let data = ExtendedAttributes.read(key, at: archive) else { return }
        var pending = [directory]
        while let url = pending.popLast() {
            try context.checkpoint()
            try FileSystemPrimitives.withOwnerWrite(url) {
                try ExtendedAttributes.write(data, name: key, at: url)
                return url
            }
            if FileSystemPrimitives.isDirectory(url) {
                pending += try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            }
        }
    }
}
