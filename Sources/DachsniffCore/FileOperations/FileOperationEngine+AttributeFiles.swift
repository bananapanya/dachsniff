import Foundation

/// 함께 고른 본 항목과 `._이름` 파일(`AttributeFile`).
extension FileOperationEngine {
    /// 함께 처리할 항목의 순서. `._이름` 파일을 본 항목 바로 앞에 둔다. 본 항목을 먼저 옮기면 볼륨에 따라 macOS가 이 파일을 지운다.
    /// `companions`는 본 항목이 함께 있는 `._` 파일의 경로다.
    static func paired(_ urls: [URL]) -> (order: [URL], companions: Set<String>) {
        guard urls.contains(where: AttributeFile.hasName) else { return (urls, []) }
        let exact = Dictionary(urls.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let folded = Dictionary(urls.map { ($0.path.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        // 대소문자만 다른 이름도 짝일 수 있다. 정말 짝인지는 볼륨이 가린다(`AttributeFile.handling`).
        func selected(_ url: URL) -> URL? { exact[url.path] ?? folded[url.path.lowercased()] }
        var order: [URL] = []
        var companions: Set<String> = []
        for url in urls where !AttributeFile.hasName(url) || selected(AttributeFile.owner(of: url)) == nil {
            var chain = [url]
            while let file = selected(AttributeFile.companion(of: chain[chain.count - 1])),
                  companions.insert(file.path).inserted {
                chain.append(file)
            }
            order += chain.reversed()
        }
        // 대소문자를 구분하는 볼륨에는 `._A`와 `._a`가 함께 있을 수 있다. `A`의 짝이 되지 못한 쪽은 따로 처리한다.
        let placed = Set(order.map(\.path))
        let rest = paired(urls.filter { !placed.contains($0.path) })
        return (order + rest.order, companions.union(rest.companions))
    }

    /// 고른 항목을 하나씩 처리한다. 본 항목과 함께 고른 `._이름` 파일은 따로 옮겨야 할 때만 `body`에 넘긴다.
    /// - Parameter folder: 대상 폴더. nil이면 항목이 있는 폴더다.
    func forEachSource(_ sources: [URL], into folder: URL?, mode: TransferMode, _ body: (URL) throws -> Void) throws {
        let (order, companions) = Self.paired(sources)
        var missing: [URL] = []
        defer { noteLeftOut(missing) }
        try forEachURL(order) { source in
            let target = folder ?? source.deletingLastPathComponent()
            let handling = companions.contains(source.path) ? handling(of: source, into: target, mode: mode) : .ordinary
            if handling == .ordinary { return try body(source) }
            try countSkipped(source, into: target, mode: mode)
            if handling == .leftOut { missing.append(source) } else if context.kind == .move { completedMoveSources.append(source) }
        }
    }

    func handling(of file: URL, into folder: URL, mode: TransferMode) -> AttributeFile.Handling {
        AttributeFile.handling(
            of: file, from: context.usesAttributeFiles(file.path), to: context.usesAttributeFiles(folder.path),
            renaming: renames(file, into: folder, mode: mode))
    }

    /// 다른 볼륨으로 옮긴 원본을 지우면 macOS가 옆의 `._이름` 파일도 지운다. 사본에 담기지 않는 내용이면 옮기지 않는다.
    func requireCompanionCarried(byMoving source: URL) throws {
        let file = AttributeFile.companion(of: source)
        guard AttributeFile.followsOwner(file), context.usesAttributeFiles(source.path),
              !AttributeFile.isReadThroughOwner(file) else { return }
        throw FileOperationError(.wouldDeleteCompanion, url: source)
    }

    /// 함께 옮기거나 담을 수 없어 원본에만 남긴 항목을 한 번에 알린다.
    func noteLeftOut(_ files: [URL]) {
        guard let first = files.first else { return }
        leftOut.append(FileOperationError(.attributeFilesLeftOut(files.count), url: first))
    }
}
