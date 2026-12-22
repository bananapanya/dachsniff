import Darwin
import Foundation

/// 확장 속성을 저장하지 못하는 볼륨(ExFAT·FAT32)에서 macOS가 `이름`의 태그 같은 속성을 담아 두는 `._이름` 파일.
/// 그런 볼륨에서는 macOS가 `이름`을 만들고 옮기고 지울 때 이 파일도 내용과 상관없이 덮어쓰고 옮기고 지운다.
/// 그래서 `이름` 옆에 다른 내용의 `._이름`을 둘 수 없다. 다른 볼륨에서는 이름만 그럴 뿐 보통 파일이다.
enum AttributeFile {
    static func hasName(_ url: URL) -> Bool {
        url.lastPathComponent.utf8.starts(with: "._".utf8)
    }

    /// `._이름`의 본 항목(`이름`)이 있을 자리.
    static func owner(of url: URL) -> URL {
        let name = String(decoding: url.lastPathComponent.utf8.dropFirst(2), as: UTF8.self)
        return url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: false)
    }

    /// `이름`의 속성이 담기는 자리(`._이름`).
    static func companion(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("._" + url.lastPathComponent, isDirectory: false)
    }

    /// 폴더 바로 아래에 있지만 FileManager의 목록(`listed`)에는 나오지 않는 `._` 파일. 어느 볼륨에서나 감춘다.
    static func hidden(in folder: URL, from listed: [URL]) -> [URL] {
        guard case .success(let listing) = DirectoryScanner.list(folder.path) else { return [] }
        let names = listing.items.indices.map(listing.name).filter { $0.utf8.starts(with: "._".utf8) }
        if names.isEmpty { return [] }
        // 폴더와 링크는 이런 이름이어도 목록에 나온다.
        let known = Set(listed.map(\.lastPathComponent))
        return names.filter { !known.contains($0) }.map { folder.appendingPathComponent($0) }
    }

    // MARK: - 내용

    /// macOS가 속성을 담아 둔 온전한 파일이거나, 디스크를 추출하지 않고 뽑아 비어 버린 파일인지.
    /// 사용자가 만든 보통 파일이거나 뒤가 잘렸으면 false.
    static func isWrittenBySystem(_ file: URL) -> Bool {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return false }
        if info.st_size == 0 { return true }
        // 머리말은 표식 4, 버전 4, 빈칸 16, 항목 수 2바이트다. 항목마다 종류, 위치, 길이가 4바이트씩 이어진다(빅 엔디언).
        var head = [UInt8](repeating: 0, count: 26 + 12 * 15)
        let count = read(descriptor, &head, head.count)
        func number(at offset: Int, _ length: Int) -> Int { head[offset..<offset + length].reduce(0) { $0 << 8 | Int($1) } }
        guard count >= 26, number(at: 0, 4) == 0x0005_1607 else { return false }
        let entries = number(at: 24, 2)
        return 26 + 12 * entries <= count && (0..<entries).allSatisfy { index in
            let entry = 26 + 12 * index
            return number(at: entry + 4, 4) + number(at: entry + 8, 4) <= Int(info.st_size)
        }
    }

    /// 확장 속성을 저장하지 못하는 볼륨에서, `file`의 내용이 본 항목의 속성으로 읽혀 본 항목과 함께 복사되는지.
    /// 비어 있거나, 속성을 가질 수 없는 항목(이름이 `._`로 시작한다) 옆에 남은 것이면 잃을 내용이 없다.
    static func isReadThroughOwner(_ file: URL) -> Bool {
        let owner = owner(of: file)
        return isWrittenBySystem(file)
            && (FileSystemPrimitives.fileSize(file) == 0 || hasName(owner) || (try? ExtendedAttributes.names(at: owner)) != nil)
    }

    /// 확장 속성을 저장하지 못하는 볼륨에서 본 항목을 옮기거나 지울 때 macOS가 함께 옮기고 지우는지.
    /// 폴더와 링크, 이름이 `._`로 시작하는 항목의 짝은 그대로 둔다.
    static func followsOwner(_ file: URL) -> Bool {
        !hasName(owner(of: file)) && FileSystemPrimitives.isRegularFile(file)
    }

    /// 확장 속성을 저장하는 볼륨에서, `file`에 든 속성을 `owner`가 이미 모두 가지고 있어 없어져도 잃을 것이 없는지.
    /// 사용자가 그런 이름으로 만든 보통 파일이나 읽을 수 없는 파일이면 false.
    static func isRedundant(_ file: URL, owner: URL) -> Bool {
        // 이 형식은 copyfile만 푼다. 속성을 저장할 수 있는 임시 폴더의 빈 파일에 풀어 비교한다.
        let unpacked = FileManager().temporaryDirectory.appendingPathComponent("dachsniff-attributes-\(UUID().uuidString)")
        let descriptor = open(unpacked.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        defer { unlink(unpacked.path) }
        let flags = copyfile_flags_t(COPYFILE_UNPACK | COPYFILE_XATTR | COPYFILE_NOFOLLOW)
        guard copyfile(file.path, unpacked.path, nil, flags) == 0,
              let names = try? ExtendedAttributes.names(at: unpacked) else { return false }
        return names.allSatisfy { name in
            if ExtendedAttributes.writtenBySystem.contains(name) { return true }
            guard let value = ExtendedAttributes.read(name, at: unpacked) else { return false }
            return value == ExtendedAttributes.read(name, at: owner) || name == resourceFork && isBlankFork(value)
        }
    }

    private static let resourceFork = "com.apple.ResourceFork"

    /// macOS는 리소스 포크가 없는 항목의 `._` 파일에도 이 문구가 든 빈 포크를 넣는다.
    private static func isBlankFork(_ value: Data) -> Bool {
        value.count == 286 && value.range(of: Data("This resource fork intentionally left blank".utf8)) != nil
    }

    // MARK: - 본 항목과 함께 옮기기

    enum Handling {
        /// 보통 파일이라 따로 옮긴다.
        case ordinary
        /// 본 항목을 따라간다. 따로 옮길 것이 없다.
        case carried
        /// 본 항목과 함께 옮기거나 담을 수 없다. 원본에만 남긴다.
        case leftOut
    }

    /// 본 항목과 함께 옮기거나 복사하는 `._이름` 파일을 어떻게 할지. 두 볼륨이 확장 속성을 저장하지 못하는지에 따라 다르다.
    /// - Parameter renaming: 같은 볼륨 안에서 이름만 바꿔 옮기는지. 그러면 macOS가 내용과 상관없이 함께 옮긴다.
    ///   폴더와 링크는 두고 가는데, 따로 옮겨 두면 본 항목이 들어오면서 지우므로 남겨 둔다.
    static func handling(of file: URL, from sourceUses: Bool, to targetUses: Bool, renaming: Bool = false) -> Handling {
        guard sourceUses || targetUses, let owner = presentOwner(of: file, ignoringCase: targetUses) else { return .ordinary }
        if renaming { return followsOwner(file) ? .carried : hasName(owner) ? .ordinary : .leftOut }
        if sourceUses ? isReadThroughOwner(file) : isRedundant(file, owner: owner) { return .carried }
        return targetUses ? .leftOut : .ordinary
    }

    /// `file`과 같은 폴더에 있는 본 항목. 확장 속성을 저장하지 못하는 볼륨은 대소문자를 구분하지 않는다. 구분하는 볼륨에서
    /// 그리로 옮기면(`ignoringCase`) 짝이 아니던 `._A`와 `a`도 짝이 된다.
    private static func presentOwner(of file: URL, ignoringCase: Bool) -> URL? {
        let owner = owner(of: file), folder = file.deletingLastPathComponent()
        if FileSystemPrimitives.exists(owner) { return owner }
        guard ignoringCase, pathconf(folder.path, _PC_CASE_SENSITIVE) == 1,
              case .success(let listing) = DirectoryScanner.list(folder.path) else { return nil }
        let name = owner.lastPathComponent.lowercased()
        return listing.items.indices.map(listing.name).first { $0.lowercased() == name }
            .map { folder.appendingPathComponent($0) }
    }

    /// `url`을 새로 놓으면 macOS가 덮어쓸 사용자의 `._이름` 파일이 있으면, 그 이름이 이미 쓰인 것으로 보고 실패한다.
    static func requireNoneOverwritten(byPlacing url: URL) throws {
        let file = companion(of: url)
        guard FileSystemPrimitives.exists(file),
              FileSystemPrimitives.usesAttributeFiles(url.deletingLastPathComponent().path),
              !isWrittenBySystem(file) else { return }
        throw FileOperationError(.alreadyExists, url: file)
    }

    /// `url`을 치웠다가 그 자리에 다시 놓을 수 있는지. 옆의 `._이름`이 보통 파일이면 함께 움직이지만, 폴더나 링크는
    /// 남아 있다가 덮어쓰인다. 치운 뒤에 막히면 항목이 숨김 이름으로 남으므로 건드리기 전에 확인한다.
    static func requireReturnable(_ url: URL) throws {
        if followsOwner(companion(of: url)) { return }
        try requireNoneOverwritten(byPlacing: url)
    }
}
