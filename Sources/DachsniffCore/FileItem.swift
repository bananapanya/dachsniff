import Foundation

/// 디렉터리 항목 하나의 표시용 스냅샷.
public struct FileItem: Equatable, Sendable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isLink: Bool
    public let isPackage: Bool
    public let isHidden: Bool
    public let size: Int64?
    public let modifiedAt: Date?
    public let createdAt: Date?
    public let kind: String?

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isLink: Bool = false,
        isPackage: Bool = false,
        isHidden: Bool = false,
        size: Int64? = nil,
        modifiedAt: Date? = nil,
        createdAt: Date? = nil,
        kind: String? = nil
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isLink = isLink
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.size = size
        self.modifiedAt = modifiedAt
        self.createdAt = createdAt
        self.kind = kind
    }

    /// 안으로 들어갈 수 있는 폴더인지 여부. `.app` 같은 패키지는 파일로 취급한다.
    public var isBrowsable: Bool { isDirectory && !isPackage }
}
