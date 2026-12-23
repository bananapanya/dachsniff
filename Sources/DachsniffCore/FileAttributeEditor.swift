import Foundation

/// 정보 가져오기 창에서 바꿀 수 있는 속성들. 실패하면 사용자에게 보여줄 `FileAttributeError`를 던진다.
///
/// 디스크를 건드리므로 백그라운드에서 부른다. 링크는 따라가지 않고 링크 자신을 바꾼다.
public struct FileAttributeEditor {
    public init() {}

    /// 잠금(사용자 변경 불가 플래그, `uchg`).
    public func setLocked(_ locked: Bool, at url: URL) throws {
        try setResourceValue(action: "잠금 설정을 변경하지", at: url) { $0.isUserImmutable = locked }
    }

    /// 숨김 플래그(`UF_HIDDEN`). 이름이 `.`로 시작하는 파일은 플래그와 무관하게 숨겨진다.
    public func setHidden(_ hidden: Bool, at url: URL) throws {
        try setResourceValue(action: "숨김 설정을 변경하지", at: url) { $0.isHidden = hidden }
    }

    /// "확장자 숨기기".
    public func setExtensionHidden(_ hidden: Bool, at url: URL) throws {
        try setResourceValue(action: "확장자 표시 설정을 변경하지", at: url) { $0.hasHiddenExtension = hidden }
    }

    public func setPermissions(_ permissions: PosixPermissions, at url: URL) throws {
        do {
            // `setAttributes`는 링크를 따라간다. 링크의 권한에서 계산한 값을 대상에 쓰면 비공개 파일이 열릴 수 있다.
            if let info = FileSystemPrimitives.lstatInfo(url), info.st_mode & S_IFMT == S_IFLNK {
                guard lchmod(url.path, mode_t(permissions.mode)) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                return
            }
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: permissions.mode)], ofItemAtPath: url.path)
        } catch {
            throw FileAttributeError.make(error, action: "권한을 변경하지", url: url)
        }
    }

    /// Finder 코멘트. 빈 문자열이면 코멘트를 지운다.
    public func setComment(_ comment: String, at url: URL) throws {
        do {
            if comment.isEmpty {
                try ExtendedAttributes.remove(ExtendedAttributes.finderComment, at: url)
            } else {
                try ExtendedAttributes.writePropertyList(comment, name: ExtendedAttributes.finderComment, at: url)
            }
        } catch {
            throw FileAttributeError.make(error, action: "설명을 변경하지", url: url)
        }
    }

    private func setResourceValue(action: String, at url: URL, _ change: (inout URLResourceValues) -> Void) throws {
        var target = URL(fileURLWithPath: url.path, isDirectory: false)
        var values = URLResourceValues()
        change(&values)
        do {
            try target.setResourceValues(values)
        } catch {
            throw FileAttributeError.make(error, action: action, url: url)
        }
    }
}
