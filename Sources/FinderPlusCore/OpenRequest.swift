import Foundation

/// 다른 앱이 FinderPlus에 보낸 "이 폴더를 열어 달라" 요청.
public enum OpenRequest: Equatable {
    /// 폴더를 연다.
    case openFolder(URL)
    /// 폴더를 열고 그 안의 항목을 선택한다("Finder에서 보기").
    case reveal(folder: URL, selecting: [URL])

    /// URL은 끝의 `/` 유무가 달라도 같은 경로면 같은 것으로 본다.
    public static func == (lhs: OpenRequest, rhs: OpenRequest) -> Bool {
        func paths(_ urls: [URL]) -> [String] { urls.map { $0.standardizedFileURL.path } }
        switch (lhs, rhs) {
        case let (.openFolder(a), .openFolder(b)):
            return paths([a]) == paths([b])
        case let (.reveal(folderA, itemsA), .reveal(folderB, itemsB)):
            return paths([folderA]) == paths([folderB]) && paths(itemsA) == paths(itemsB)
        default:
            return false
        }
    }
}

/// 들어온 URL 목록을 `OpenRequest`로 바꾼다. 파일 시스템 확인은 주입받아 테스트할 수 있다.
public struct OpenRequestParser {
    /// 폴더면 true, 파일이면 false, 없으면 nil.
    public typealias DirectoryCheck = (URL) -> Bool?

    private let isDirectory: DirectoryCheck

    public init(isDirectory: @escaping DirectoryCheck = OpenRequestParser.fileSystemCheck) {
        self.isDirectory = isDirectory
    }

    public static func fileSystemCheck(_ url: URL) -> Bool? {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return nil }
        return directory.boolValue
    }

    /// `application(_:open:)`로 들어온 URL. 폴더는 열고, 파일은 그 폴더에서 선택해 보여 준다.
    /// 파일이 아닌 URL과 없는 경로는 버린다. 순서를 지키고 겹친 것은 한 번만 쓴다.
    public func requests(opening urls: [URL]) -> [OpenRequest] {
        var requests: [OpenRequest] = []
        var files: [URL] = []
        for url in clean(urls) {
            switch isDirectory(url) {
            case true: requests.append(.openFolder(url))
            case false: files.append(url)
            case nil: continue
            }
        }
        return requests + grouped(files)
    }

    /// "Finder에서 보기"로 들어온 항목. 폴더도 열지 않고 그 부모 폴더에서 선택한다(Finder와 같다).
    /// 부모 폴더가 없는 `/`만 직접 연다.
    public func requests(revealing urls: [URL]) -> [OpenRequest] {
        let items = clean(urls).filter { isDirectory($0) != nil }
        let root = items.filter { $0.path == "/" }.map(OpenRequest.openFolder)
        return root + grouped(items.filter { $0.path != "/" })
    }

    // MARK: - 내부

    /// 파일 URL만 남기고 표준화한다. 파일 참조 URL(`/.file/id=`)은 경로 URL로 바꾼다.
    private func clean(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.compactMap { url -> URL? in
            guard url.isFileURL, let resolved = (url as NSURL).filePathURL else { return nil }
            let standard = resolved.standardizedFileURL
            return seen.insert(standard.path).inserted ? standard : nil
        }
    }

    /// 같은 부모 폴더의 항목을 묶는다. 부모의 첫 등장 순서를 지킨다.
    private func grouped(_ items: [URL]) -> [OpenRequest] {
        var order: [URL] = []
        var byParent: [URL: [URL]] = [:]
        for item in items {
            let parent = item.deletingLastPathComponent().standardizedFileURL
            if byParent[parent] == nil { order.append(parent) }
            byParent[parent, default: []].append(item)
        }
        return order.map { .reveal(folder: $0, selecting: byParent[$0] ?? []) }
    }
}
