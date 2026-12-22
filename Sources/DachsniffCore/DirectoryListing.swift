import Foundation

/// 디렉터리 한 단계를 읽은 결과. 이름은 버퍼 하나에 모으고, 검색용 접기는 잠금 밖에서 미리 해 둔다.
struct DirectoryListing {
    struct Item {
        var nameRange: Range<Int>
        /// 접은 이름. nil이면 원래 이름과 같다.
        var foldRange: Range<Int>?
        /// `.directory`, `.symlink`, `.selfHidden`만 쓴다.
        var kind: EntryFlags
        /// 논리 크기(바이트). 폴더는 0.
        var size: Int64
        /// 디스크에서 차지하는 크기(할당 크기). 성긴 파일·압축 파일은 `size`보다 작다. 폴더는 0.
        var allocated: Int64
        var modified: Int64
        /// 다른 볼륨이 마운트된 폴더.
        var isMountPoint: Bool

        var isDirectory: Bool { kind.contains(.directory) }
    }

    var bytes: [UInt8] = []
    var items: [Item] = []
    /// 있지만 속성을 읽지 못해 `items`에 넣지 않은 항목이 있는지.
    var lacksEntries = false

    init() {}

    mutating func append(
        name: UnsafeBufferPointer<UInt8>,
        kind: EntryFlags,
        size: Int64,
        allocated: Int64? = nil,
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
            allocated: allocated ?? size,
            modified: modified,
            isMountPoint: isMountPoint
        ))
    }

    /// `allocated`가 nil이면 `size`와 같다고 본다.
    mutating func append(
        name: String, kind: EntryFlags, size: Int64 = 0, allocated: Int64? = nil, modified: Int64 = 0
    ) {
        let utf8 = Array(name.utf8)
        utf8.withUnsafeBufferPointer {
            append(name: $0, kind: kind, size: size, allocated: allocated, modified: modified)
        }
    }

    func name(at index: Int) -> String {
        String(decoding: bytes[items[index].nameRange], as: UTF8.self)
    }

    func nameBytes(at index: Int) -> ArraySlice<UInt8> {
        bytes[items[index].nameRange]
    }
}
