import Foundation

/// 디렉터리 한 단계를 읽은 결과. 이름은 버퍼 하나에 모으고, 검색용 접기는 잠금 밖에서 미리 해 둔다.
struct DirectoryListing {
    struct Item {
        var nameRange: Range<Int>
        /// 접은 이름. nil이면 원래 이름과 같다.
        var foldRange: Range<Int>?
        /// `.directory`, `.symlink`, `.selfHidden`만 쓴다.
        var kind: EntryFlags
        var size: Int64
        var modified: Int64
        /// 다른 볼륨이 마운트된 폴더.
        var isMountPoint: Bool

        var isDirectory: Bool { kind.contains(.directory) }
    }

    var bytes: [UInt8] = []
    var items: [Item] = []

    init() {}

    mutating func append(
        name: UnsafeBufferPointer<UInt8>,
        kind: EntryFlags,
        size: Int64,
        modified: Int64,
        isMountPoint: Bool = false
    ) {
        let nameStart = bytes.count
        bytes.append(contentsOf: name)
        let nameRange = nameStart..<bytes.count
        let foldStart = bytes.count
        let folded = NameFolding.appendFolded(name, to: &bytes)
        var kind = kind
        if name.first == UInt8(ascii: ".") { kind.insert(.selfHidden) }
        items.append(Item(
            nameRange: nameRange,
            foldRange: folded ? foldStart..<bytes.count : nil,
            kind: kind,
            size: size,
            modified: modified,
            isMountPoint: isMountPoint
        ))
    }

    mutating func append(name: String, kind: EntryFlags, size: Int64 = 0, modified: Int64 = 0) {
        let utf8 = Array(name.utf8)
        utf8.withUnsafeBufferPointer { append(name: $0, kind: kind, size: size, modified: modified) }
    }

    func name(at index: Int) -> String {
        String(decoding: bytes[items[index].nameRange], as: UTF8.self)
    }

    func nameBytes(at index: Int) -> ArraySlice<UInt8> {
        bytes[items[index].nameRange]
    }
}
