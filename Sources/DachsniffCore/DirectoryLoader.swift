import Foundation

/// 디렉터리 한 단계의 항목을 읽는다.
public struct DirectoryLoader {
    private static let keys: Set<URLResourceKey> = [
        .nameKey, .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .isAliasFileKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey, .localizedTypeDescriptionKey,
    ]

    public init() {}

    public func load(_ directory: URL, includeHidden: Bool) throws -> [FileItem] {
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(Self.keys),
            options: options
        )
        return urls.map(makeItem)
    }

    /// 항목 하나를 읽는다(검색 결과, 작업 결과). 없으면 nil.
    public func item(at url: URL) -> FileItem? {
        guard (try? url.checkResourceIsReachable()) == true else { return nil }
        return makeItem(url)
    }

    private func makeItem(_ url: URL) -> FileItem {
        let values = try? url.resourceValues(forKeys: Self.keys)
        let isDirectory = (values?.isDirectory ?? false) || isLinkToDirectory(url, values)
        let fileSize = values?.fileSize.map { Int64($0) }

        return FileItem(
            url: url,
            name: values?.name ?? url.lastPathComponent,
            isDirectory: isDirectory,
            isLink: values?.isSymbolicLink == true || values?.isAliasFile == true,
            isPackage: values?.isPackage ?? false,
            isHidden: values?.isHidden ?? false,
            size: isDirectory ? nil : fileSize,
            modifiedAt: values?.contentModificationDate,
            createdAt: values?.creationDate,
            kind: values?.localizedTypeDescription
        )
    }

    /// 폴더를 가리키는 심볼릭 링크는 폴더처럼 탐색할 수 있게 한다.
    private func isLinkToDirectory(_ url: URL, _ values: URLResourceValues?) -> Bool {
        guard values?.isSymbolicLink == true else { return false }
        let target = url.resolvingSymlinksInPath()
        let targetValues = try? target.resourceValues(forKeys: [.isDirectoryKey])
        return targetValues?.isDirectory ?? false
    }
}
