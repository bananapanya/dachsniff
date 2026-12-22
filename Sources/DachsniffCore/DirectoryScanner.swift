import Foundation

/// `getattrlistbulk`로 디렉터리 한 단계를 읽는다. 항목마다 `stat`을 부르지 않으므로 빠르다.
/// 심볼릭 링크는 따라가지 않는다(링크 자체를 항목으로 본다).
enum DirectoryScanner {
    enum Failure: Error, Equatable {
        /// 권한이 없다(전체 디스크 접근 권한이 필요한 경우 포함).
        case permissionDenied
        /// 그 사이 지워졌거나 폴더가 아니다.
        case notFound
        case other(Int32)
    }

    private static let bufferSize = 256 * 1024

    static func list(_ path: String) -> Result<DirectoryListing, Failure> {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return .failure(failure(errno)) }
        defer { close(fd) }

        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = ATTR_CMN_RETURNED_ATTRS | attrgroup_t(
            ATTR_CMN_ERROR | ATTR_CMN_NAME | ATTR_CMN_OBJTYPE | ATTR_CMN_MODTIME | ATTR_CMN_FLAGS
        )
        request.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
        request.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH | ATTR_FILE_DATAALLOCSIZE)

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }
        var listing = DirectoryListing()
        while true {
            let count = getattrlistbulk(fd, &request, buffer, bufferSize, 0)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                return .failure(failure(errno))
            }
            var entry = UnsafeRawPointer(buffer)
            for _ in 0..<count {
                let length = Int(entry.loadUnaligned(as: UInt32.self))
                parseEntry(entry, into: &listing)
                entry += length
            }
        }
        return .success(listing)
    }

    /// 항목 하나. 속성은 요청한 비트 순서대로, 실제로 돌려받은 것(`returned`)만 4바이트 정렬로 들어 있다.
    private static func parseEntry(_ entry: UnsafeRawPointer, into listing: inout DirectoryListing) {
        var field = entry + MemoryLayout<UInt32>.size
        let returned = field.loadUnaligned(as: attribute_set_t.self)
        field += MemoryLayout<attribute_set_t>.size
        let common = returned.commonattr

        if common & attrgroup_t(ATTR_CMN_ERROR) != 0 {
            let error = field.loadUnaligned(as: UInt32.self)
            field += 4
            if error != 0 {
                listing.lacksEntries = true
                return
            }
        }
        guard common & attrgroup_t(ATTR_CMN_NAME) != 0 else { return }
        let nameRef = field.loadUnaligned(as: attrreference_t.self)
        let namePointer = (field + Int(nameRef.attr_dataoffset)).assumingMemoryBound(to: UInt8.self)
        let nameLength = max(0, Int(nameRef.attr_length) - 1) // 끝의 NUL 제외
        field += MemoryLayout<attrreference_t>.size

        var objectType: UInt32 = 0
        if common & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 {
            objectType = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var modified: Int64 = 0
        if common & attrgroup_t(ATTR_CMN_MODTIME) != 0 {
            modified = Int64(field.loadUnaligned(as: timespec.self).tv_sec)
            field += MemoryLayout<timespec>.size
        }
        var fileFlags: UInt32 = 0
        if common & attrgroup_t(ATTR_CMN_FLAGS) != 0 {
            fileFlags = field.loadUnaligned(as: UInt32.self)
            field += 4
        }
        var isMountPoint = false
        if returned.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0 {
            isMountPoint = field.loadUnaligned(as: UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
            field += 4
        }
        var size: Int64 = 0
        if returned.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 {
            size = field.loadUnaligned(as: Int64.self)
            field += 8
        }
        // 비트 순서상 데이터 길이(0x200) 다음이 할당 크기(0x400)다.
        var allocated: Int64 = 0
        if returned.fileattr & attrgroup_t(ATTR_FILE_DATAALLOCSIZE) != 0 {
            allocated = field.loadUnaligned(as: Int64.self)
            field += 8
        }

        var kind: EntryFlags = []
        if objectType == UInt32(VDIR.rawValue) { kind.insert(.directory) }
        if objectType == UInt32(VLNK.rawValue) { kind.insert(.symlink) }
        if fileFlags & UInt32(UF_HIDDEN) != 0 { kind.insert(.selfHidden) }
        listing.append(
            name: UnsafeBufferPointer(start: namePointer, count: nameLength),
            kind: kind,
            size: kind.contains(.directory) ? 0 : size,
            allocated: kind.contains(.directory) ? 0 : allocated,
            modified: modified,
            isMountPoint: isMountPoint
        )
    }

    private static func failure(_ code: Int32) -> Failure {
        switch code {
        case EACCES, EPERM: return .permissionDenied
        case ENOENT, ENOTDIR, ELOOP: return .notFound
        default: return .other(code)
        }
    }

    /// 디스크에 저장된 이름 그대로. 읽을 수 없으면 nil.
    static func storedName(of path: String) -> String? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_NAME)
        var buffer = [UInt8](repeating: 0, count: 1024)
        guard getattrlist(path, &request, &buffer, buffer.count, UInt32(FSOPT_NOFOLLOW)) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw in
            // 전체 길이(4바이트) 다음에 이름의 위치와 길이(끝의 0 포함)가 온다.
            let reference = raw.loadUnaligned(fromByteOffset: 4, as: attrreference_t.self)
            let start = 4 + Int(reference.attr_dataoffset), count = Int(reference.attr_length) - 1
            guard count > 0, start + count <= raw.count else { return nil }
            return String(decoding: raw[start..<start + count], as: UTF8.self)
        }
    }

    /// 항목 하나의 속성을 `lstat`으로 읽는다. 없으면 nil. 할당 크기는 `st_blocks`(512바이트 단위)로 센다.
    static func attributes(of path: String) -> DiskAttributes? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        var kind: EntryFlags = []
        switch info.st_mode & S_IFMT {
        case S_IFDIR: kind.insert(.directory)
        case S_IFLNK: kind.insert(.symlink)
        default: break
        }
        if info.st_flags & UInt32(UF_HIDDEN) != 0 { kind.insert(.selfHidden) }
        if CanonicalPath.lastComponent(of: path).hasPrefix(".") { kind.insert(.selfHidden) }
        let isDirectory = kind.contains(.directory)
        let size = isDirectory ? 0 : Int64(info.st_size)
        let allocated = isDirectory ? 0 : Int64(info.st_blocks) * 512
        return (kind, size, allocated, Int64(info.st_mtimespec.tv_sec))
    }
}
