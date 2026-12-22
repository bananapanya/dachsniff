import Foundation

/// 어떤 자리의 항목이 앞서 본 뒤로 바뀌었는지 가리는 값. 폴더(패키지)면 안에 든 모든 파일의 크기와 수정일을 담는다.
/// 심볼릭 링크는 따라가지 않는다. 실행할 때마다 달라지므로 저장하지 않는다.
public struct ItemSignature: Equatable {
    let kind: SeenItem.Kind
    private var fileCount = 0
    /// 파일마다 섞은 값을 더한다. 읽은 순서와 상관없고, 여러 스레드가 나눠 센 것을 합칠 수 있다.
    private var digest = 0

    /// 아직 아무 파일도 세지 않은 폴더.
    static let emptyFolder = ItemSignature(kind: .folder)

    private init(kind: SeenItem.Kind) {
        self.kind = kind
    }

    init(kind: SeenItem.Kind, size: Int64, modified: Int64) {
        self.init(kind: kind)
        var hasher = Hasher()
        hasher.combine(size)
        hasher.combine(modified)
        fileCount = 1
        digest = hasher.finalize()
    }

    /// 폴더 안의 항목이나, 나눠 센 다른 부분을 더한다.
    mutating func add(_ other: ItemSignature) {
        fileCount += other.fileCount
        digest &+= other.digest
    }

    /// 지금 디스크에 있는 항목. 없거나 안을 다 읽지 못하면 nil.
    static func now(at url: URL, checkpoint: () throws -> Void) rethrows -> ItemSignature? {
        guard let found = DirectoryScanner.attributes(of: url.path) else { return nil }
        guard found.kind.contains(.directory) else {
            let isLink = found.kind.contains(.symlink)
            return ItemSignature(kind: isLink ? .link : .file, size: isLink ? 0 : found.size, modified: found.modified)
        }
        var result = emptyFolder
        var folders = [url.path]
        while let folder = folders.popLast() {
            try checkpoint()
            guard case .success(let listing) = DirectoryScanner.list(folder), !listing.lacksEntries else { return nil }
            for index in listing.items.indices {
                let item = listing.items[index]
                if !item.isDirectory {
                    result.add(SeenItem(item).signature)
                } else if !item.isMountPoint {
                    folders.append(CanonicalPath.child(listing.name(at: index), of: folder))
                }
            }
        }
        return result
    }
}
