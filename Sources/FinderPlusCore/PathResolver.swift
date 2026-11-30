import Foundation

public enum PathResolutionError: LocalizedError, Equatable {
    case empty
    case notAbsolute(String)
    case notFound(String)
    case notDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "경로가 비어 있습니다."
        case .notAbsolute(let path):
            return "절대 경로가 아닙니다: \(path)"
        case .notFound(let path):
            return "경로를 찾을 수 없습니다: \(path)"
        case .notDirectory(let path):
            return "폴더가 아닙니다: \(path)"
        }
    }
}

/// 사용자가 입력한 경로 문자열을 검증해 폴더 URL로 바꾼다.
public struct PathResolver {
    public init() {}

    public func resolveDirectory(_ input: String) throws -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PathResolutionError.empty }

        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw PathResolutionError.notAbsolute(trimmed) }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory) else {
            throw PathResolutionError.notFound(trimmed)
        }
        guard isDirectory.boolValue else { throw PathResolutionError.notDirectory(trimmed) }

        return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
    }
}
