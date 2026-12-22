import Foundation

/// 항목 하나의 실패. 메시지는 사용자에게 그대로 보여 줄 수 있는 한국어다.
public struct FileOperationError: Error, Equatable, LocalizedError {
    public enum Kind: Equatable {
        case permissionDenied
        case readOnlyVolume
        case diskFull
        /// 볼륨이 받는 파일 크기 한도를 넘는다(FAT32는 4GB).
        case fileTooLarge
        /// 본 항목과 함께 옮기거나 담을 수 없는 `._이름` 항목(몇 개인지)을 원본에 남겼다. `url`은 그 첫 항목이다.
        case attributeFilesLeftOut(Int)
        /// 원본을 지우면 macOS가 옆의 `._이름` 파일까지 지우는데, 사본에 담기지 않는 내용이라 옮기지 않았다.
        case wouldDeleteCompanion
        /// 휴지통이 없는 위치다(네트워크 볼륨 등).
        case trashUnavailable
        case notFound
        case itemChanged
        /// 대상 이름이 이미 있다(되돌리기 중 원래 자리가 차 있는 경우 등).
        case alreadyExists
        /// 폴더를 그 자신이나 하위 폴더 안으로 복사·이동하려 했다.
        case destinationInsideSource
        /// 폴더를 그 안에 든 항목으로 대치하려 했다.
        case replacingAncestor
        case invalidName(RenameProblem)
        /// 압축 도구가 실패했다.
        case archiveFailed
        /// 대소문자만 다른 이름이 들어 있어 이 볼륨에 다 풀 수 없다.
        case archiveNamesCollide
        case other
    }

    public let kind: Kind
    /// 실패한 항목(원본 쪽).
    public let url: URL
    /// 시스템이 준 원래 오류. 진단용.
    public let underlying: NSError?

    public init(_ kind: Kind, url: URL, underlying: NSError? = nil) {
        self.kind = kind
        self.url = url
        self.underlying = underlying
    }

    public static func == (lhs: FileOperationError, rhs: FileOperationError) -> Bool {
        lhs.kind == rhs.kind && lhs.url == rhs.url
    }

    public var errorDescription: String? { message }

    public var message: String {
        let name = url.lastPathComponent
        switch kind {
        case .permissionDenied: return "“\(name)” 항목에 접근할 권한이 없습니다."
        case .readOnlyVolume: return "볼륨이 읽기 전용이라 “\(name)” 항목을 변경할 수 없습니다."
        case .diskFull: return "디스크 공간이 부족하여 “\(name)” 항목을 처리할 수 없습니다."
        case .fileTooLarge: return "“\(name)” 파일이 너무 커서 이 디스크에 저장할 수 없습니다. FAT32로 포맷한 디스크에는 4GB보다 작은 파일만 저장할 수 있습니다."
        case .attributeFilesLeftOut(let count):
            let items = count > 1 ? "“\(name)” 외 \(count - 1)개 항목은" : "“\(name)” 항목은"
            return "\(items) 함께 옮기거나 복사할 수 없어 원래 위치에 그대로 두었습니다. USB 메모리에 흔한 형식(exFAT, FAT32)에서는 macOS가 “._”로 시작하는 이름에 태그 같은 정보를 저장합니다."
        case .wouldDeleteCompanion:
            return "“\(name)” 항목을 옮기면 옆에 있는 “._\(name)” 파일이 지워지므로 옮기지 않았습니다. 대신 복사할 수 있습니다."
        case .trashUnavailable: return "“\(name)” 항목이 있는 위치에서는 휴지통을 사용할 수 없습니다."
        case .itemChanged: return "“\(name)” 항목이 변경되어 작업을 중단했습니다."
        case .notFound: return "“\(name)” 항목을 찾을 수 없습니다."
        case .alreadyExists: return "“\(name)” 이름의 항목이 이미 있습니다."
        case .destinationInsideSource: return "“\(name)” 폴더를 자기 자신이나 하위 폴더로 옮기거나 복사할 수 없습니다."
        case .replacingAncestor: return "“\(name)” 폴더를 그 안에 있는 항목으로 대치할 수 없습니다."
        case .invalidName(let problem): return problem.message
        case .archiveNamesCollide:
            return "“\(name)” 안에 대소문자만 다른 이름이 있어 이 디스크에 모두 풀 수 없습니다."
        case .archiveFailed: return "“\(name)” 항목의 압축 작업 중 오류가 발생했습니다."
        case .other:
            let reason = underlying?.localizedDescription ?? "알 수 없는 오류"
            return "“\(name)” 항목을 처리하지 못했습니다. (\(reason))"
        }
    }

    /// 시스템 오류를 분류한다. Cocoa 오류 코드와 그 밑의 POSIX 오류를 모두 본다.
    public static func classify(_ error: Error, url: URL) -> FileOperationError {
        if let own = error as? FileOperationError { return own }
        let nsError = error as NSError
        return FileOperationError(kind(of: nsError), url: url, underlying: nsError)
    }

    private static func kind(of error: NSError) -> Kind {
        if error.domain == NSPOSIXErrorDomain {
            return kind(posix: Int32(error.code))
        }
        if error.domain == NSCocoaErrorDomain {
            switch error.code {
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError: return .permissionDenied
            case NSFileWriteVolumeReadOnlyError: return .readOnlyVolume
            case NSFileWriteOutOfSpaceError: return .diskFull
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return .notFound
            case NSFileWriteFileExistsError: return .alreadyExists
            case NSFeatureUnsupportedError: return .trashUnavailable
            default: break
            }
        }
        if let inner = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return kind(of: inner)
        }
        return .other
    }

    private static func kind(posix code: Int32) -> Kind {
        switch code {
        case EACCES, EPERM: return .permissionDenied
        case EROFS: return .readOnlyVolume
        case ENOSPC, EDQUOT: return .diskFull
        case EFBIG: return .fileTooLarge
        case ENOENT: return .notFound
        case EEXIST, ENOTEMPTY: return .alreadyExists
        default: return .other
        }
    }
}
