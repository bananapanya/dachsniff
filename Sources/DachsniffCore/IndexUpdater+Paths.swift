import Foundation

extension IndexUpdater {
    /// 다른 경로 아래에 있는 경로를 뺀다.
    func collapse(_ paths: [String]) -> [String] {
        let sorted = Set(paths.map(CanonicalPath.trimmed)).sorted { $0.utf8.count < $1.utf8.count }
        var result: [String] = []
        for path in sorted where !result.contains(where: { CanonicalPath.isSameOrDescendant(path, of: $0) }) {
            result.append(path)
        }
        return result
    }

    func depth(of path: String) -> Int {
        path.utf8.reduce(0) { $1 == UInt8(ascii: "/") ? $0 + 1 : $0 }
    }
}
