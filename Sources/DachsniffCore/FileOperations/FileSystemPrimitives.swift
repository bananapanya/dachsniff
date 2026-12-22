import Darwin
import Foundation

/// 파일 작업 엔진이 쓰는 저수준 도우미. 심볼릭 링크는 따라가지 않는다(링크 자체가 항목이다).
enum FileSystemPrimitives {
    static func lstatInfo(_ url: URL) -> stat? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info : nil
    }

    /// 깨진 심볼릭 링크도 "있음"으로 본다. 이름이 차지되어 있기 때문이다.
    static func exists(_ url: URL) -> Bool {
        lstatInfo(url) != nil
    }

    /// 심볼릭 링크가 가리키는 폴더는 폴더로 보지 않는다.
    static func isDirectory(_ url: URL) -> Bool {
        guard let info = lstatInfo(url) else { return false }
        return (info.st_mode & S_IFMT) == S_IFDIR
    }

    static func isRegularFile(_ url: URL) -> Bool {
        lstatInfo(url).map { ($0.st_mode & S_IFMT) == S_IFREG } ?? false
    }

    static func isPackage(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
    }

    /// 볼륨 식별자. 없는 경로면 가장 가까운 있는 상위 폴더의 볼륨.
    static func device(_ url: URL) -> dev_t? {
        // 있는 항목이 대부분이다. 비싼 표준화는 상위 폴더로 올라가야 할 때만 한다.
        if let info = lstatInfo(url) { return info.st_dev }
        var current = url.standardizedFileURL
        while true {
            if let info = lstatInfo(current) { return info.st_dev }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
    }

    static func sameVolume(_ lhs: URL, _ rhs: URL) -> Bool {
        sameVolume([lhs], rhs)
    }

    /// 모두 `folder`와 같은 볼륨에 있는지. 끌어 놓기에서 수만 개를 한 번에 묻는다.
    static func sameVolume(_ urls: [URL], _ folder: URL) -> Bool {
        guard let target = device(folder) else { return false }
        return urls.allSatisfy { device($0) == target }
    }

    /// 경로 표기(대소문자, 심볼릭 링크 경유)와 무관하게 같은 항목인지.
    static func sameItem(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let left = lstatInfo(lhs), let right = lstatInfo(rhs) else { return false }
        return left.st_dev == right.st_dev && left.st_ino == right.st_ino
    }

    /// 두 폴더 경로가 같은 폴더인지. 폴더 쪽 심볼릭 링크는 따라간다(링크로 가리킨 폴더 안에 놓이기 때문이다).
    static func sameFolder(_ lhs: URL, _ rhs: URL) -> Bool {
        var left = stat()
        var right = stat()
        guard stat(lhs.path, &left) == 0, stat(rhs.path, &right) == 0 else { return false }
        return left.st_dev == right.st_dev && left.st_ino == right.st_ino
    }

    /// `folder`가 `item` 자신이거나 그 하위인지. 폴더 쪽은 링크를 따라간 실제 경로로 올라가며 비교한다.
    static func isSameOrDescendant(_ folder: URL, of item: URL) -> Bool {
        guard let target = lstatInfo(item), (target.st_mode & S_IFMT) == S_IFDIR else { return false }
        return lineage(of: folder).contains(FileItemIdentity(target))
    }

    /// 링크를 따라간 실제 `folder`와 그 상위 폴더 전부.
    static func lineage(of folder: URL) -> Set<FileItemIdentity> {
        var result: Set<FileItemIdentity> = []
        var path = realPath(folder)
        while let current = path {
            if let identity = FileItemIdentity(URL(fileURLWithPath: current)) { result.insert(identity) }
            path = CanonicalPath.parent(of: current)
        }
        return result
    }

    static func realPath(_ url: URL) -> String? {
        guard let resolved = realpath(url.path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// 대상 이름이 이미 있으면 실패하는 이름 바꾸기(경쟁 중에 덮어쓰지 않기 위해).
    static func renameExclusive(_ source: URL, to destination: URL) throws {
        try AttributeFile.requireNoneOverwritten(byPlacing: destination)
        if renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return }
        // ExFAT·FAT32와 일부 네트워크 볼륨에는 이 기능이 없다. 이름이 빈 것을 확인한 직후에 바꾼다.
        guard errno == ENOTSUP else { throw posixError(errno, url: source) }
        guard !exists(destination) else { throw posixError(EEXIST, url: source) }
        guard rename(source.path, destination.path) == 0 else { throw posixError(errno, url: source) }
    }

    /// 대소문자만 바꾸는 이름 변경처럼 대상이 원본 자신일 때 쓴다.
    static func renameReplacing(_ source: URL, to destination: URL) throws {
        let info = lstatInfo(source)
        let locked = (info?.st_flags ?? 0) & UInt32(UF_IMMUTABLE) != 0
        if locked, let info { _ = lchflags(source.path, info.st_flags & ~UInt32(UF_IMMUTABLE)) }
        let status = rename(source.path, destination.path)
        let code = errno
        if locked, let info { _ = lchflags((status == 0 ? destination : source).path, info.st_flags) }
        if status != 0 { throw posixError(code, url: source) }
    }

    /// 잠긴(uchg) 항목은 이름을 바꿀 수 없어, 잠금을 잠시 풀고 옮긴 뒤 새 위치에서 다시 잠근다.
    static func renameExclusivePreservingLock(_ source: URL, to destination: URL) throws {
        guard let info = lstatInfo(source), info.st_flags & UInt32(UF_IMMUTABLE) != 0 else {
            try renameExclusive(source, to: destination)
            return
        }
        _ = lchflags(source.path, info.st_flags & ~UInt32(UF_IMMUTABLE))
        do {
            try renameExclusive(source, to: destination)
            _ = lchflags(destination.path, info.st_flags)
        } catch {
            _ = lchflags(source.path, info.st_flags)
            throw error
        }
    }

    /// 파일의 논리 크기. 폴더와 링크는 0.
    static func fileSize(_ url: URL) -> Int64 {
        guard let info = lstatInfo(url), (info.st_mode & S_IFMT) == S_IFREG else { return 0 }
        return Int64(info.st_size)
    }

    static func modificationDate(_ url: URL) -> Date? {
        guard let info = lstatInfo(url) else { return nil }
        let spec = info.st_mtimespec
        return Date(timeIntervalSince1970: TimeInterval(spec.tv_sec) + TimeInterval(spec.tv_nsec) / 1e9)
    }

    /// copyfile(3)는 데이터를 실제로 복사할 때 생성일을 옮기지 않아 수정일로 바뀐다. 원본의 생성일로 맞춘다.
    static func copyCreationDate(from source: String, to destination: String) {
        var original = stat(), copy = stat()
        guard lstat(source, &original) == 0, lstat(destination, &copy) == 0 else { return }
        var date = original.st_birthtimespec
        guard date.tv_sec > 0,
              date.tv_sec != copy.st_birthtimespec.tv_sec || date.tv_nsec != copy.st_birthtimespec.tv_nsec else { return }
        var attributes = attrlist()
        attributes.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attributes.commonattr = attrgroup_t(bitPattern: ATTR_CMN_CRTIME)
        let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
        let locked = copy.st_flags & locks != 0
        if locked { _ = lchflags(destination, copy.st_flags & ~locks) }
        _ = setattrlist(destination, &attributes, &date, MemoryLayout<timespec>.size, UInt32(FSOPT_NOFOLLOW))
        if locked { _ = lchflags(destination, copy.st_flags) }
    }

    /// 확장 속성을 직접 저장하지 못해 macOS가 `._이름` 파일로 나눠 두는 볼륨인지(ExFAT, FAT32 등).
    static func usesAttributeFiles(_ path: String) -> Bool {
        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES)
        var reply: (length: UInt32, capabilities: vol_capabilities_attr_t) = (0, vol_capabilities_attr_t())
        guard getattrlist(path, &request, &reply, MemoryLayout.size(ofValue: reply), 0) == 0 else { return false }
        let bit = UInt32(VOL_CAP_INT_EXTENDED_ATTR), interfaces = Int(VOL_CAPABILITIES_INTERFACES)
        let (known, supported) = withUnsafeBytes(of: reply.capabilities) { bytes in
            let words = bytes.bindMemory(to: UInt32.self)
            // vol_capabilities_attr_t는 capabilities[4], valid[4] 순서다.
            return (words[4 + interfaces] & bit != 0, words[interfaces] & bit != 0)
        }
        return known && !supported
    }

    static func posixError(_ code: Int32, url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
    }

    static func isSymbolicLink(_ url: URL) -> Bool {
        lstatInfo(url).map { ($0.st_mode & S_IFMT) == S_IFLNK } ?? false
    }

    /// 쓰기 금지 항목의 속성을 쓰거나 폴더를 다른 폴더로 옮기는 동안만 소유자 쓰기를 켠다.
    /// `body`는 끝난 뒤의 위치를 돌려준다. 엔진이 만든 임시 항목에만 쓴다.
    @discardableResult
    static func withOwnerWrite(_ url: URL, _ body: () throws -> URL) throws -> URL {
        guard let info = lstatInfo(url), (info.st_mode & S_IFMT) != S_IFLNK, info.st_mode & S_IWUSR == 0 else {
            return try body()
        }
        let mode = info.st_mode & 0o7777
        _ = chmod(url.path, mode | S_IWUSR)
        do {
            let result = try body()
            _ = chmod(result.path, mode)
            return result
        } catch {
            _ = chmod(url.path, mode)
            throw error
        }
    }

    /// 빈 폴더만 지운다. 비어 있지 않으면 `ENOTEMPTY`로 실패한다.
    /// `rmdir(2)`는 `._`로 시작하는 파일만 남은 폴더를 그 파일째 지우므로 먼저 확인한다.
    /// - Parameter disposable: 폴더와 함께 지워져도 되는 `._` 파일.
    static func removeEmptyFolder(_ url: URL, disposable: [URL] = []) throws {
        let names = Set(disposable.map(\.lastPathComponent))
        guard case .success(let listing) = DirectoryScanner.list(url.path),
              listing.items.indices.allSatisfy({ names.contains(listing.name(at: $0)) }) else {
            throw posixError(ENOTEMPTY, url: url)
        }
        guard rmdir(url.path) == 0 else { throw posixError(errno, url: url) }
    }

    /// 엔진이 만든 임시 항목을 통째로 지운다. 복사본 안에 잠긴 항목이나 쓰기 금지 폴더가 있어도 지울 수 있게
    /// 잠금과 쓰기 금지를 먼저 푼다. 심볼릭 링크는 따라가지 않는다. 사용자의 항목에는 쓰지 않는다.
    static func removeTemporaryTree(_ url: URL) {
        guard exists(url) else { return }
        let fileManager = FileManager()
        if (try? fileManager.removeItem(at: url)) != nil { return }
        makeRemovable(url)
        try? fileManager.removeItem(at: url)
    }

    /// 지우기 시작하면 끝까지 지울 수 있는지. 잠긴 항목이나 쓰기 금지 폴더가 있으면 false.
    static func isRemovableTree(_ url: URL) -> Bool {
        guard let info = lstatInfo(url) else { return true }
        if info.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND) != 0 { return false }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { return true }
        guard let children = try? FileManager().contentsOfDirectory(atPath: url.path) else { return false }
        if children.isEmpty { return true }
        return access(url.path, W_OK | X_OK) == 0
            && children.allSatisfy { isRemovableTree(url.appendingPathComponent($0)) }
    }

    private static func makeRemovable(_ url: URL) {
        guard let info = lstatInfo(url) else { return }
        let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
        if info.st_flags & locks != 0 {
            _ = lchflags(url.path, info.st_flags & ~locks)
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { return }
        _ = chmod(url.path, (info.st_mode & 0o7777) | mode_t(S_IRWXU))
        for child in (try? FileManager().contentsOfDirectory(atPath: url.path)) ?? [] {
            makeRemovable(url.appendingPathComponent(child))
        }
    }

    /// 같은 폴더 안의 숨김 임시 이름. 취소·실패 때 지우고, 성공하면 최종 이름으로 바꾼다.
    static func temporarySibling(for destination: URL) -> URL {
        let token = UUID().uuidString.prefix(8)
        // 이름 길이 한도(NFD UTF-16 255단위)를 넘지 않게 원래 이름은 앞부분만 쓴다. 글자 수로 자르면
        // 이모지처럼 한 글자가 여러 단위인 이름에서 한도를 넘어 복사 자체가 실패한다.
        let base = FinderNaming.prefix(destination.lastPathComponent, fitting: 60)
        let name = ".\(base).dachsniff-\(token)"
        return destination.deletingLastPathComponent().appendingPathComponent(name)
    }
}

/// 항목의 정체(볼륨과 inode). 같은 경로에 다른 항목이 들어왔는지 가리는 데 쓴다.
struct FileItemIdentity: Hashable, Codable {
    let device: dev_t
    let inode: ino_t

    init?(_ url: URL) {
        guard let info = FileSystemPrimitives.lstatInfo(url) else { return nil }
        self.init(info)
    }

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }
}
