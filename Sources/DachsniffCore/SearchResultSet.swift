import Foundation

/// 칸 안 검색의 결과 모음. 여러 곳(Spotlight, 퀵서치 색인, 작업 결과)에서 오는 항목을 경로로 합친다.
///
/// 순서는 들어온 순서다(표시할 때 목록이 정렬한다). 상한을 넘는 항목은 버리고 `isCapped`를 켠다.
public struct SearchResultSet {
    public let limit: Int
    public private(set) var items: [FileItem] = []
    /// 결과가 더 있을 수 있는지(상한에 닿았거나 한 출처가 잘라서 줬다).
    public private(set) var isCapped = false
    private var paths: Set<String> = []

    public init(limit: Int) {
        self.limit = limit
    }

    public var count: Int { items.count }

    public func contains(_ url: URL) -> Bool {
        paths.contains(Self.key(url))
    }

    /// 처음 보는 항목만 더하고 더한 항목을 돌려준다. `includeHidden`이 false면 숨김 항목은 버린다.
    /// `ignoringLimit`이면 상한을 보지 않는다(사용자의 작업 결과처럼 꼭 보여야 하는 항목).
    @discardableResult
    public mutating func merge(_ newItems: [FileItem], includeHidden: Bool = true, ignoringLimit: Bool = false) -> [FileItem] {
        var added: [FileItem] = []
        for item in newItems where includeHidden || !item.isHidden {
            guard ignoringLimit || items.count < limit else {
                isCapped = true
                break
            }
            if paths.insert(Self.key(item.url)).inserted {
                items.append(item)
                added.append(item)
            }
        }
        return added
    }

    /// 한 출처가 상한 때문에 결과를 잘라서 줬을 때.
    public mutating func markCapped() {
        isCapped = true
    }

    /// 경로가 맞는 항목을 뺀다(지워졌거나 옮겨진 항목). 뺀 수를 돌려준다.
    @discardableResult
    public mutating func remove(_ urls: [URL]) -> Int {
        let gone = Set(urls.map(Self.key)).intersection(paths)
        guard !gone.isEmpty else { return 0 }
        items.removeAll { gone.contains(Self.key($0.url)) }
        paths.subtract(gone)
        return gone.count
    }

    /// 숨김 항목을 뺀다(숨김 파일 보기를 껐을 때).
    public mutating func removeHidden() {
        remove(items.filter(\.isHidden).map(\.url))
    }

    /// 경로 비교 키. 끝의 "/"와 `.`·`..`를 글자로만 정리한다.
    /// `standardizedFileURL`은 파일이 있을 때만 `/private`를 떼므로, 지워진 항목의 키가 달라져 쓰지 않는다.
    static func key(_ url: URL) -> String {
        url.standardized.path
    }
}
