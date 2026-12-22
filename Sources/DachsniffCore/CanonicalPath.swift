import Foundation

/// FSEvents가 보고하는 형태의 경로로 바꾼다. 심볼릭 링크를 풀고(`/var` → `/private/var`),
/// 대소문자·정규화는 디스크에 저장된 그대로 맞춘다.
enum CanonicalPath {
    static func resolve(_ path: String) -> String {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        if fd < 0 {
            return resolveWithoutOpening(path)
        }
        defer { close(fd) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return resolveWithoutOpening(path) }
        return String(cString: buffer)
    }

    /// 파일이거나 열 수 없는 경로. `realpath`로 링크만 푼다.
    private static func resolveWithoutOpening(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return trimmed(path) }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// 끝의 `/`를 뗀다. 루트(`/`)는 그대로 둔다.
    static func trimmed(_ path: String) -> String {
        var path = path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    /// `path`가 `ancestor`와 같거나 그 아래에 있는지.
    static func isSameOrDescendant(_ path: String, of ancestor: String) -> Bool {
        if ancestor == "/" { return path.hasPrefix("/") }
        guard path.hasPrefix(ancestor) else { return false }
        let rest = path.utf8.dropFirst(ancestor.utf8.count)
        return rest.isEmpty || rest.first == UInt8(ascii: "/")
    }

    /// 마지막 성분을 뗀 상위 경로. 루트의 상위는 nil.
    static func parent(of path: String) -> String? {
        guard path != "/", let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return nil }
        if slash == path.utf8.startIndex { return "/" }
        return String(path[..<slash])
    }

    /// `folder` 안의 `name`.
    static func child(_ name: String, of folder: String) -> String {
        folder.hasSuffix("/") ? folder + name : folder + "/" + name
    }

    static func lastComponent(of path: String) -> String {
        guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return path }
        return String(path[path.utf8.index(after: slash)...])
    }
}
