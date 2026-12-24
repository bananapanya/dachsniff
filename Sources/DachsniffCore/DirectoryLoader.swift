import Foundation

/// 디렉터리 한 단계의 항목을 읽는다.
public struct DirectoryLoader {
    private static let keys: Set<URLResourceKey> = [
        .nameKey, .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .isAliasFileKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey, .isVolumeKey,
    ]

    public init() {}

    public func load(_ directory: URL, includeHidden: Bool, isCancelled: () -> Bool = { false }) throws -> [FileItem] {
        if isCancelled() { throw CancellationError() }
        var options: FileManager.DirectoryEnumerationOptions = [.skipsSubdirectoryDescendants]
        if !includeHidden { options.insert(.skipsHiddenFiles) }
        // 열거기는 시작점의 심볼릭 링크를 따라가지 않는다. 대상에서 읽는다.
        let isLink = (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        let root = isLink ? directory.resolvingSymlinksInPath() : directory
        var failure: Error?
        guard let entries = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(Self.keys), options: options,
            errorHandler: { _, error in failure = error; return false }
        ) else { throw failure ?? CocoaError(.fileReadUnknown) }

        // 경로 전체와 표시 모델 전체를 동시에 보관하지 않는다. 임시 속성은 묶음마다 해제한다.
        var items: [FileItem] = []
        // 상위에 심볼릭 링크가 있으면 열거기는 링크를 푼 경로를 준다. 화면 경로는 `directory` 아래로 유지한다.
        var parent: URL?
        var finished = false
        var lookup = Lookup()
        while !finished {
            if isCancelled() { throw CancellationError() }
            autoreleasepool {
                for _ in 0..<128 {
                    guard let url = entries.nextObject() as? URL else { finished = true; break }
                    if items.isEmpty, url.deletingLastPathComponent().path != directory.path { parent = directory }
                    items.append(makeItem(url, parent: parent, lookup: &lookup))
                }
            }
        }
        if let failure { throw failure }
        return items
    }

    /// 항목 하나를 읽는다(검색 결과, 작업 결과). 없으면 nil.
    public func item(at url: URL) -> FileItem? {
        guard (try? url.checkResourceIsReachable()) == true else { return nil }
        var lookup = Lookup()
        return makeItem(url, lookup: &lookup)
    }

    /// 여러 항목을 차례로 읽는다(검색 결과). 없는 것은 뺀다. 취소되면 nil.
    public func items(at urls: [URL], isCancelled: () -> Bool = { false }) -> [FileItem]? {
        var lookup = Lookup()
        var items: [FileItem] = []
        items.reserveCapacity(urls.count)
        for start in stride(from: 0, to: urls.count, by: 128) {
            if isCancelled() { return nil }
            autoreleasepool {
                for url in urls[start..<min(start + 128, urls.count)] where (try? url.checkResourceIsReachable()) == true {
                    items.append(makeItem(url, lookup: &lookup))
                }
            }
        }
        return items
    }

    /// 폴더에 그 이름으로 저장된 항목. 없으면 nil.
    /// 대소문자를 가리지 않는 볼륨은 옛 이름으로 물어도 항목을 내준다. 저장된 이름이 다르면 그 이름은 사라진 것이다.
    public func item(named name: String, in folder: URL) -> FileItem? {
        guard let item = item(at: folder.appendingPathComponent(name)) else { return nil }
        let isOtherCase = item.name != name && item.name.caseInsensitiveCompare(name) == .orderedSame
        return isOtherCase ? nil : item
    }

    /// 목록 하나를 읽는 동안 항목끼리 나누어 쓰는 것.
    private struct Lookup {
        var kinds: [String: String] = [:]
        var links = LinkTargetReader()
    }

    private func makeItem(_ url: URL, parent: URL? = nil, lookup: inout Lookup) -> FileItem {
        let values = try? url.resourceValues(forKeys: Self.keys)
        // 폴더를 가리키는 심볼릭 링크는 폴더처럼 탐색할 수 있게 한다.
        let isDirectory = values?.isDirectory == true || values?.isSymbolicLink == true && lookup.links.leadsToFolder(url)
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
            kind: kind(of: url, values, cache: &lookup.kinds)
        )
    }

    /// 종류 이름은 항목마다 물으면 읽기 시간의 대부분을 쓴다. 보통 파일은 확장자로 정해지므로 확장자마다,
    /// 확장자 없는 보통 폴더는 모두 같으므로 한 번만 묻는다. 확장자 없는 파일은 내용에 따라 다를 수 있다.
    private func kind(of url: URL, _ values: URLResourceValues?, cache: inout [String: String]) -> String? {
        let ext = url.pathExtension
        let isPlainFolder = values?.isDirectory == true && values?.isPackage == false && values?.isVolume == false && ext.isEmpty
        let isPlainFile = values?.isDirectory == false && !ext.isEmpty
        let isShared = (isPlainFolder || isPlainFile) && values?.isSymbolicLink == false && values?.isAliasFile == false
        // 폴더의 자리는 확장자와 겹치지 않는 빈 문자열이다.
        if isShared, let known = cache[ext] { return known }
        let kind = (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription
        if isShared { cache[ext] = kind }
        return kind
    }
}
