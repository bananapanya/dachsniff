import Foundation
import os

/// 파일명 검색 조건.
public struct SearchQuery: Equatable {
    public enum ItemKind: Equatable {
        case any, filesOnly, foldersOnly
    }

    public enum Sort: Equatable {
        /// 정확히 같은 이름 → 이름이 검색어로 시작 → 부분 일치. 같으면 얕은 경로, 짧은 이름, 이름순.
        case relevance
        /// 이름순(접은 이름의 앞 16바이트 기준).
        case name(ascending: Bool)
        case modificationDate(ascending: Bool)
        case size(ascending: Bool)
    }

    /// 공백으로 나눈 낱말이 모두 이름에 들어 있어야 한다(AND). 대소문자·발음 기호·NFC/NFD를 가리지 않는다.
    /// 비어 있으면 다른 조건만으로 고른다.
    public var text: String
    public var kind: ItemKind
    /// 이 확장자 중 하나로 끝나는 이름만. 점은 있어도 없어도 된다. 비어 있으면 제한 없음.
    public var extensions: [String]
    /// 이 폴더 아래(자신 제외)에 있는 항목만. 실제 경로(심볼릭 링크가 풀린 형태)로 준다.
    public var underPath: String?
    /// false면 숨김 항목과 숨김 폴더 아래 항목을 뺀다.
    public var includeHidden: Bool
    public var sort: Sort
    /// 결과 페이지. `offset`부터 `limit`개.
    public var offset: Int
    public var limit: Int

    public init(
        text: String,
        kind: ItemKind = .any,
        extensions: [String] = [],
        underPath: String? = nil,
        includeHidden: Bool = true,
        sort: Sort = .relevance,
        offset: Int = 0,
        limit: Int = 100
    ) {
        self.text = text
        self.kind = kind
        self.extensions = extensions
        self.underPath = underPath
        self.includeHidden = includeHidden
        self.sort = sort
        self.offset = offset
        self.limit = limit
    }
}

/// 검색 결과 항목 하나.
public struct SearchHit: Equatable {
    public enum Match: Int, Comparable {
        case exact = 0, prefix, substring

        public static func < (lhs: Match, rhs: Match) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public let id: FileIndex.EntryID
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let isHidden: Bool
    public let size: Int64
    public let modificationDate: Date
    public let match: Match

    public var url: URL { URL(fileURLWithPath: path, isDirectory: isDirectory) }
}

/// 검색 결과 한 페이지.
public struct SearchPage: Equatable {
    /// 조건에 맞는 전체 항목 수.
    public let totalCount: Int
    public let offset: Int
    public let hits: [SearchHit]
    /// 검색에 걸린 시간(초).
    public let elapsed: TimeInterval

    public static let empty = SearchPage(totalCount: 0, offset: 0, hits: [], elapsed: 0)
}

public enum SearchError: Error, Equatable {
    case cancelled
}

/// 검색 취소 표시. 입력할 때마다 앞 검색을 취소하는 데 쓴다. 어느 스레드에서 불러도 된다.
public final class SearchCancellation {
    private let flag = OSAllocatedUnfairLock(initialState: false)

    public init() {}

    public func cancel() {
        flag.withLock { $0 = true }
    }

    public var isCancelled: Bool {
        flag.withLock { $0 }
    }
}
