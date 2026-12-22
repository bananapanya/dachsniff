import Foundation

public enum PathResolutionError: LocalizedError, Equatable {
    case empty
    case notAbsolute(String)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "경로가 비어 있습니다."
        case .notAbsolute(let path):
            return "절대 경로가 아닙니다: \(path)"
        case .notFound(let path):
            return "경로를 찾을 수 없습니다: \(path)"
        }
    }
}

/// 사용자가 입력한 경로 문자열을 열 폴더와 고를 파일로 바꾼다. 디스크를 읽으므로 메인 스레드에서 부르지 않는다.
///
/// 다른 곳에서 붙여 넣은 모양도 받는다: 따옴표로 감싼 경로, 터미널의 `\ `, `file://` 주소.
/// 적힌 그대로의 이름이 디스크에 있으면 그것이 먼저다.
public struct PathResolver {
    public struct Target: Equatable {
        public let folder: URL
        /// 파일의 경로를 입력했으면 그 파일. `folder`는 그 상위 폴더다.
        public let file: URL?
    }

    public init() {}

    public func resolve(_ input: String) throws -> Target {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PathResolutionError.empty }
        let paths = Self.readings(of: text).map { ($0 as NSString).expandingTildeInPath }.filter { $0.hasPrefix("/") }
        guard !paths.isEmpty else { throw PathResolutionError.notAbsolute(text) }
        for path in paths {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            let url = URL(fileURLWithPath: path, isDirectory: isDirectory.boolValue).standardizedFileURL
            guard !isDirectory.boolValue else { return Target(folder: url, file: nil) }
            // 대소문자를 다르게 적어도 열린다. 목록에서 찾을 수 있게 디스크에 적힌 이름으로 바꾼다.
            let name = (try? url.resourceValues(forKeys: [.nameKey]))?.name ?? url.lastPathComponent
            let folder = url.deletingLastPathComponent()
            return Target(folder: folder, file: folder.appendingPathComponent(name, isDirectory: false))
        }
        throw PathResolutionError.notFound(text)
    }

    /// 입력을 경로로 읽는 방법들, 먼저 시도할 것부터.
    private static func readings(of text: String) -> [String] {
        var readings = [text]
        if text.lowercased().hasPrefix("file:") {
            readings.append(URL(string: text)?.path ?? String(text.dropFirst("file://".count)))
        }
        if let quote = text.first, "'\"".contains(quote), text.count > 2, text.last == quote {
            readings.append(String(text.dropFirst().dropLast()))
        }
        if text.contains("\\") {
            readings.append(text.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression))
        }
        return readings
    }
}
