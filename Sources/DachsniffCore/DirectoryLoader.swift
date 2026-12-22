import Foundation

/// 디렉터리 한 단계의 항목을 읽는다.
public struct DirectoryLoader {
    private static let keys: Set<URLResourceKey> = [
        .nameKey, .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .isAliasFileKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey,
    ]

    public init() {}

    public func load(_ directory: URL, includeHidden: Bool, isCancelled: () -> Bool = { false }) throws -> [FileItem] {
        if isCancelled() { throw CancellationError() }
        var options: FileManager.DirectoryEnumerationOptions = [.skipsSubdirectoryDescendants]
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        // 열거기는 시작점의 심볼릭 링크를 따라가지 않는다. 대상에서 읽되 화면 경로는 링크 아래로 유지한다.
        let isLink = (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        let root = isLink ? directory.resolvingSymlinksInPath() : directory
        var failure: Error?
        guard let entries = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(Self.keys), options: options,
            errorHandler: { _, error in failure = error; return false }
        ) else { throw failure ?? CocoaError(.fileReadUnknown) }

        // 경로 전체와 표시 모델 전체를 동시에 보관하지 않는다. 임시 속성은 묶음마다 해제한다.
        var items: [FileItem] = []
        var finished = false
        var kinds: [String: String] = [:]
        while !finished {
            if isCancelled() { throw CancellationError() }
            autoreleasepool {
                for _ in 0..<128 {
                    guard let url = entries.nextObject() as? URL else { finished = true; break }
                    items.append(makeItem(url, parent: isLink ? directory : nil, kinds: &kinds))
                }
            }
        }
        if let failure { throw failure }
        return items
    }

    /// 항목 하나를 읽는다(검색 결과, 작업 결과). 없으면 nil.
    public func item(at url: URL) -> FileItem? {
        guard (try? url.checkResourceIsReachable()) == true else { return nil }
        var kinds: [String: String] = [:]
        return makeItem(url, kinds: &kinds)
    }

    private func makeItem(_ url: URL, parent: URL? = nil, kinds: inout [String: String]) -> FileItem {
        let values = try? url.resourceValues(forKeys: Self.keys)
        let isDirectory = (values?.isDirectory ?? false) || isLinkToDirectory(url, values)
        let fileSize = values?.fileSize.map { Int64($0) }

        // 미리 읽은 리소스 속성이 화면에 남는 URL마다 중복 보관되지 않게 한다.
        var location = parent?.appendingPathComponent(url.lastPathComponent, isDirectory: url.hasDirectoryPath) ?? url
        location.removeAllCachedResourceValues()
        return FileItem(
            url: location,
            name: values?.name ?? url.lastPathComponent,
            isDirectory: isDirectory,
            isLink: values?.isSymbolicLink == true || values?.isAliasFile == true,
            isPackage: values?.isPackage ?? false,
            isHidden: values?.isHidden ?? false,
            size: isDirectory ? nil : fileSize,
            modifiedAt: values?.contentModificationDate,
            createdAt: values?.creationDate,
            kind: kind(of: url, values, cache: &kinds)
        )
    }

    /// 종류 이름은 항목마다 물으면 읽기 시간의 대부분을 쓴다. 보통 파일은 확장자로 정해지므로 확장자마다 한 번만 묻는다.
    private func kind(of url: URL, _ values: URLResourceValues?, cache: inout [String: String]) -> String? {
        let ext = url.pathExtension
        let plain = values?.isDirectory == false && values?.isSymbolicLink == false && values?.isAliasFile == false && !ext.isEmpty
        if plain, let known = cache[ext] { return known }
        let kind = (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription
        if plain { cache[ext] = kind }
        return kind
    }

    /// 폴더를 가리키는 심볼릭 링크는 폴더처럼 탐색할 수 있게 한다.
    private func isLinkToDirectory(_ url: URL, _ values: URLResourceValues?) -> Bool {
        guard values?.isSymbolicLink == true else { return false }
        let target = url.resolvingSymlinksInPath()
        let targetValues = try? target.resourceValues(forKeys: [.isDirectoryKey])
        return targetValues?.isDirectory ?? false
    }
}
