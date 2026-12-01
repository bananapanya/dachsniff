import Foundation

/// 목록 행에 덧붙이는 장식: 태그와 iCloud 상태.
public struct ItemDecoration: Equatable {
    public let tags: [FinderTag]
    public let cloud: CloudSyncInfo

    public init(tags: [FinderTag] = [], cloud: CloudSyncInfo = .notInCloud) {
        self.tags = tags
        self.cloud = cloud
    }

    public static let empty = ItemDecoration()
}

/// 여러 URL의 태그와 iCloud 상태를 한 번에 읽는다. 디스크를 읽으므로 반드시 메인 스레드 밖에서 부른다.
///
/// 결과는 URL 키로 돌려주므로 목록의 정렬·갱신과 무관하게 행에 붙일 수 있다.
public struct ItemDecorationLoader {
    private let tagService = TagService()
    private let cloudReader = CloudSyncReader()

    public init() {}

    /// - Parameter isCancelled: 목록이 바뀌어 결과가 필요 없어지면 true를 돌려준다.
    ///   취소되면 그때까지 읽은 항목만 담아 돌려준다.
    public func load(_ urls: [URL], isCancelled: () -> Bool = { false }) -> [URL: ItemDecoration] {
        var result: [URL: ItemDecoration] = [:]
        result.reserveCapacity(urls.count)
        for url in urls {
            if isCancelled() { break }
            result[url] = ItemDecoration(tags: tagService.tags(of: url), cloud: cloudReader.status(of: url))
        }
        return result
    }

    /// 구조적 동시성 호출용. 비격리 async 함수라 메인 액터가 아닌 곳에서 돌고,
    /// 호출한 태스크가 취소되면 읽기를 멈춘다.
    public func loadAsync(_ urls: [URL]) async -> [URL: ItemDecoration] {
        load(urls, isCancelled: { Task.isCancelled })
    }
}
