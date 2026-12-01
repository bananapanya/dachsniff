import Foundation

/// Finder의 "정보 가져오기"가 보여주는 항목 하나의 스냅샷.
public struct FileInfo: Equatable {
    public let url: URL
    /// 화면에 표시하는 이름(확장자 숨김 설정과 지역화 반영).
    public let displayName: String
    /// 실제 파일 이름.
    public let fileName: String
    public let pathExtension: String
    public let isExtensionHidden: Bool
    public let kind: String

    public let isDirectory: Bool
    public let isPackage: Bool
    public let isSymbolicLink: Bool
    /// Finder 별칭 파일인지(심볼릭 링크와 별개).
    public let isAlias: Bool
    /// 별칭 또는 심볼릭 링크가 가리키는 곳. 해석하지 못하면 nil.
    public let linkTarget: URL?

    /// 논리 크기(바이트). 폴더(패키지 포함)는 nil이며 `FolderSizeCalculator`로 따로 구한다.
    public let size: Int64?
    /// 디스크 점유 크기(바이트). 폴더는 nil.
    public let sizeOnDisk: Int64?
    public let createdAt: Date?
    public let modifiedAt: Date?
    /// 마지막으로 연 날짜. Spotlight 기록이 없으면 접근 시각으로 대신한다.
    public let lastOpenedAt: Date?

    /// 상위 폴더.
    public let parentURL: URL
    public var parentPath: String { parentURL.path }

    public let isLocked: Bool
    public let isHidden: Bool
    public let ownerName: String?
    public let groupName: String?
    public let permissions: PosixPermissions?

    /// 다운로드한 곳(kMDItemWhereFroms). 보통 [파일 주소, 페이지 주소].
    public let whereFroms: [String]
    /// Finder 코멘트. 읽을 수 없으면 nil.
    public let comment: String?

    public let volumeName: String?
    public let volumeAvailableCapacity: Int64?
    public let volumeTotalCapacity: Int64?

    /// 목록에서 크기를 따로 계산해야 하는 항목인지.
    public var needsFolderSize: Bool { isDirectory && size == nil }
}

/// 여러 항목을 선택했을 때 보여주는 요약.
public struct FileInfoSummary: Equatable {
    public let count: Int
    public let folderCount: Int
    /// 파일의 논리 크기 합계. 폴더는 포함하지 않는다(폴더 크기는 계산이 끝난 뒤 UI가 더한다).
    public let totalSize: Int64
    public let totalSizeOnDisk: Int64
    /// 모든 항목의 종류가 같으면 그 종류.
    public let commonKind: String?
    /// 크기를 따로 계산해야 하는 폴더들.
    public let foldersNeedingSize: [URL]

    public init(_ infos: [FileInfo]) {
        count = infos.count
        folderCount = infos.filter(\.isDirectory).count
        totalSize = infos.reduce(0) { $0 + ($1.size ?? 0) }
        totalSizeOnDisk = infos.reduce(0) { $0 + ($1.sizeOnDisk ?? 0) }
        let kinds = Set(infos.map(\.kind))
        commonKind = kinds.count == 1 ? kinds.first : nil
        foldersNeedingSize = infos.filter(\.needsFolderSize).map(\.url)
    }
}
