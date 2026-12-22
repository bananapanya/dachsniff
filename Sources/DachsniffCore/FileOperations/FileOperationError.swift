import Foundation

/// 항목 하나의 실패. 메시지는 사용자에게 그대로 보여 줄 수 있는 한국어다.
public struct FileOperationError: Error, Equatable, LocalizedError {
    public enum Kind: Equatable {
        case permissionDenied
        case readOnlyVolume
        case diskFull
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
        case ENOENT: return .notFound
        case EEXIST, ENOTEMPTY: return .alreadyExists
        default: return .other
        }
    }
}
