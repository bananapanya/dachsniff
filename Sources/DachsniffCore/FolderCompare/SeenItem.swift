import Foundation

/// 비교할 때 본 항목의 종류, 크기, 수정일. 심볼릭 링크는 따라가지 않는다.
/// 폴더(패키지)면 안에 든 파일을 합친 값인데, 비교하지 않는 파일(`FolderCompareNames`)은 넣지 않는다.
/// 백업 뒤에 macOS나 NAS가 만든 파일 때문에 백업 쪽이 최신으로 보이면, 온전한 원본을 덮어쓰게 되기 때문이다.
public struct SeenItem: Equatable {
    public enum Kind: Equatable {
        case file, folder, link

        init(_ item: DirectoryListing.Item) {
            self = item.isDirectory ? .folder : item.kind.contains(.symlink) ? .link : .file
        }
    }

    public let kind: Kind
    /// 논리 크기(바이트). 링크는 0.
    public let size: Int64
    /// 폴더 안의 파일 수. 폴더가 아니면 1.
    public let fileCount: Int
    /// 수정일(1970년부터의 초). 폴더면 안에서 가장 나중에 바뀐 파일의 것이고, 파일이 없으면 폴더 자신의 것이다.
    public let modified: Int64
    /// 그 뒤로 바뀌었는지 가리는 값. 비교하지 않는 파일까지 담는다.
    let signature: ItemSignature

    /// 파일이나 링크, 또는 안을 보지 않은 폴더.
    public init(kind: Kind, size: Int64, modified: Int64) {
        self.init(
            kind: kind, size: size, fileCount: 1, modified: modified,
            signature: ItemSignature(kind: kind, size: size, modified: modified))
    }

    init(_ item: DirectoryListing.Item) {
        let kind = Kind(item)
        self.init(kind: kind, size: kind == .file ? item.size : 0, modified: item.modified)
    }

    fileprivate init(kind: Kind, size: Int64, fileCount: Int, modified: Int64, signature: ItemSignature) {
        self.kind = kind
        self.size = size
        self.fileCount = fileCount
        self.modified = modified
        self.signature = signature
    }

    public var modificationDate: Date { Date(timeIntervalSince1970: TimeInterval(modified)) }
}

/// 폴더 안의 파일을 세며 모으는 값. 여러 스레드가 나눠 센 것을 합칠 수 있다.
struct FolderTally {
    private var size: Int64 = 0
    private var fileCount = 0
    private var newest: Int64?
    private var signature = ItemSignature.emptyFolder

    /// 폴더가 아닌 항목 하나.
    /// - Parameter isCompared: 비교하는 파일인지. 아니면 나중에 바뀌었는지 가리는 데만 쓴다.
    mutating func add(_ item: DirectoryListing.Item, isCompared: Bool) {
        let seen = SeenItem(item)
        signature.add(seen.signature)
        guard isCompared else { return }
        fileCount += 1
        size &+= seen.size
        newest = max(newest ?? seen.modified, seen.modified)
    }

    mutating func add(_ other: FolderTally) {
        fileCount += other.fileCount
        size &+= other.size
        if let date = other.newest { newest = max(newest ?? date, date) }
        signature.add(other.signature)
    }

    func item(folderModified: Int64) -> SeenItem {
        SeenItem(kind: .folder, size: size, fileCount: fileCount, modified: newest ?? folderModified, signature: signature)
    }
}
