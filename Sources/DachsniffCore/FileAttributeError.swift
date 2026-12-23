import Foundation

/// 속성·태그·iCloud 변경이 실패했을 때 사용자에게 그대로 보여줄 수 있는 오류.
public struct FileAttributeError: LocalizedError, Equatable {
    public enum Reason: Equatable {
        case notFound
        case permissionDenied
        case readOnlyVolume
        case unsupported
        case notSynced
        case other(String)

        public var message: String {
            switch self {
            case .notFound: return "항목을 찾을 수 없습니다."
            case .permissionDenied: return "권한이 없습니다. 항목이 잠겨 있거나 소유자가 아닐 수 있습니다."
            case .readOnlyVolume: return "읽기 전용 볼륨입니다."
            case .unsupported: return "이 볼륨에서는 지원하지 않는 기능입니다."
            case .notSynced: return "iCloud Drive에 있는 항목이 아닙니다."
            case .other(let text): return text
            }
        }
    }

    /// 하지 못한 일. "못했습니다" 앞에 오는 꼴로 쓴다. 예: "잠금 설정을 변경하지".
    public let action: String
    public let fileName: String
    public let reason: Reason

    public init(action: String, fileName: String, reason: Reason) {
        self.action = action
        self.fileName = fileName
        self.reason = reason
    }

    public var errorDescription: String? {
        "“\(fileName)” 항목의 \(action) 못했습니다. \(reason.message)"
    }

    /// 시스템 오류를 사용자용 이유로 바꾼다.
    static func make(_ error: Error, action: String, url: URL) -> FileAttributeError {
        FileAttributeError(action: action, fileName: url.lastPathComponent, reason: reason(for: error))
    }

    static func reason(for error: Error) -> Reason {
        let nsError = error as NSError
        switch (nsError.domain, nsError.code) {
        case (NSPOSIXErrorDomain, Int(ENOENT)), (NSCocoaErrorDomain, NSFileNoSuchFileError),
             (NSCocoaErrorDomain, NSFileReadNoSuchFileError):
            return .notFound
        case (NSPOSIXErrorDomain, Int(EPERM)), (NSPOSIXErrorDomain, Int(EACCES)),
             (NSCocoaErrorDomain, NSFileWriteNoPermissionError), (NSCocoaErrorDomain, NSFileReadNoPermissionError):
            return .permissionDenied
        case (NSPOSIXErrorDomain, Int(EROFS)), (NSCocoaErrorDomain, NSFileWriteVolumeReadOnlyError):
            return .readOnlyVolume
        case (NSPOSIXErrorDomain, Int(ENOTSUP)), (NSPOSIXErrorDomain, Int(EINVAL)):
            return .unsupported
        default:
            if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
                let inner = reason(for: underlying)
                if case .other = inner {} else { return inner }
            }
            return .other(nsError.localizedDescription)
        }
    }
}
