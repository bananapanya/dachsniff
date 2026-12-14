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
        try runArchiveTool("/usr/bin/tar", arguments: [
            "-xkf", archive.path, "--no-same-owner", "--no-same-permissions", "-C", contents.path
        ], source: archive)
        try context.checkpoint()
        try preserveQuarantine(from: archive, in: contents)
        let children = try fileManager.contentsOfDirectory(at: contents, includingPropertiesForKeys: nil)
        guard !children.isEmpty else { throw FileOperationError(.archiveFailed, url: archive) }

        func publish(_ url: URL, as proposed: String) throws {
            try context.checkpoint()
            let taken = FinderNaming.takenChecker(in: folder)
            let name = taken(proposed) ? FinderNaming.keepBothName(
                for: proposed, hasExtension: !FileSystemPrimitives.isDirectory(url), isTaken: taken
            ) : proposed
            let destination = folder.appendingPathComponent(name)
            try FileSystemPrimitives.renameExclusivePreservingLock(url, to: destination)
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

    /// 다운로드한 아카이브의 출처 표시를 새 파일에도 유지한다. 링크의 대상은 건드리지 않는다.
    private func preserveQuarantine(from archive: URL, in directory: URL) throws {
        let key = "com.apple.quarantine"
        guard let data = ExtendedAttributes.read(key, at: archive) else { return }
        var pending = [directory]
        while let url = pending.popLast() {
            try context.checkpoint()
            try ExtendedAttributes.write(data, name: key, at: url)
            if FileSystemPrimitives.isDirectory(url) {
                pending += try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            }
        }
    }
}
