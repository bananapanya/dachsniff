import Foundation

/// 확장 속성(xattr) 읽기·쓰기. 링크는 따라가지 않고 링크 자신의 속성을 다룬다.
///
/// 태그·코멘트·다운로드 출처 같은 Finder 메타데이터가 여기에 저장된다.
/// 지원하지 않는 볼륨(FAT 등)에서는 쓰기가 `ENOTSUP`으로 실패한다.
enum ExtendedAttributes {
    static let userTags = "com.apple.metadata:_kMDItemUserTags"
    static let finderComment = "com.apple.metadata:kMDItemFinderComment"
    static let whereFroms = "com.apple.metadata:kMDItemWhereFroms"
    static let lastUsedDate = "com.apple.lastuseddate#PS"
    /// 예전 색 레이블이 들어 있는 32바이트 구조체.
    static let finderInfo = "com.apple.FinderInfo"
    /// 사용자가 정한 내용이 아니라 macOS가 항목을 만들거나 열 때 적는 속성.
    static let writtenBySystem: Set = ["com.apple.provenance", "com.apple.quarantine", lastUsedDate]

    /// 붙어 있는 속성의 이름. 읽을 수 없으면 오류.
    static func names(at url: URL) throws -> [String] {
        for _ in 0..<3 {
            let size = listxattr(url.path, nil, 0, XATTR_NOFOLLOW)
            if size == 0 { return [] }
            var buffer = [CChar](repeating: 0, count: max(size, 0))
            let read = size < 0 ? size : listxattr(url.path, &buffer, size, XATTR_NOFOLLOW)
            if read >= 0 {
                return buffer.prefix(read).split(separator: 0).map { String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) }
            }
            if errno != ERANGE { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        throw POSIXError(.ERANGE)
    }

    /// 속성이 없거나 읽을 수 없으면 nil. 읽은 값을 고쳐 다시 쓸 때는 둘을 구별하는 `value(_:at:)`를 쓴다.
    static func read(_ name: String, at url: URL) -> Data? {
        (try? value(name, at: url)) ?? nil
    }

    /// 속성이 없으면 nil, 읽을 수 없으면 오류.
    static func value(_ name: String, at url: URL) throws -> Data? {
        let path = url.path
        // 크기를 묻고 읽는 사이에 값이 커질 수 있어 몇 번 다시 시도한다.
        for _ in 0..<3 {
            let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            if size == 0 { return Data() }
            var buffer = [UInt8](repeating: 0, count: max(size, 0))
            let read = size < 0 ? size : getxattr(path, name, &buffer, size, 0, XATTR_NOFOLLOW)
            if read >= 0 { return Data(buffer.prefix(read)) }
            if errno == ENOATTR { return nil }
            if errno != ERANGE { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        throw POSIXError(.ERANGE)
    }

    static func write(_ data: Data, name: String, at url: URL) throws {
        let result = data.withUnsafeBytes {
            setxattr(url.path, name, $0.baseAddress, data.count, 0, XATTR_NOFOLLOW)
        }
        if result != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// 없는 속성을 지우는 것은 오류가 아니다.
    static func remove(_ name: String, at url: URL) throws {
        if removexattr(url.path, name, XATTR_NOFOLLOW) != 0, errno != ENOATTR {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    // MARK: - 속성 목록(plist)

    static func readPropertyList(_ name: String, at url: URL) -> Any? {
        guard let data = read(name, at: url), !data.isEmpty else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }

    static func writePropertyList(_ value: Any, name: String, at url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        try write(data, name: name, at: url)
    }
}
