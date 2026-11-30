import Foundation

/// 퀵서치 색인에서 뺄 폴더 목록. 저장 위치(UserDefaults)를 주입받는다.
///
/// 경로는 표준화(`..`·끝 `/` 정리)해서 저장한다. 이미 제외된 폴더 안의 폴더는 추가하지 않고,
/// 상위 폴더를 추가하면 그 안에 있던 항목은 정리한다. 조회는 폴더 경계로 비교한다(`/a/b`는 `/a/bc`를 포함하지 않는다).
public final class SearchSettingsStore {
    private static let key = "search.excludedFolders"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private static func normalized(_ url: URL) -> String {
        url.standardizedFileURL.path.precomposedStringWithCanonicalMapping
    }

    private static func contains(_ parent: String, _ child: String) -> Bool {
        child == parent || child.hasPrefix(parent == "/" ? "/" : parent + "/")
    }

    /// 제외한 폴더, 경로 순.
    public var excludedFolders: [URL] {
        paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private var paths: [String] {
        (defaults.stringArray(forKey: Self.key) ?? []).sorted()
    }

    /// 이미 제외된 폴더(또는 그 안)이면 false.
    @discardableResult
    public func addExcludedFolder(_ folder: URL) -> Bool {
        let path = Self.normalized(folder)
        let current = paths
        guard !current.contains(where: { Self.contains($0, path) }) else { return false }
        defaults.set(current.filter { !Self.contains(path, $0) } + [path], forKey: Self.key)
        return true
    }

    public func removeExcludedFolder(_ folder: URL) {
        let path = Self.normalized(folder)
        defaults.set(paths.filter { $0 != path }, forKey: Self.key)
    }

    /// 색인에서 빼야 하는 경로인가(제외 폴더 자신이거나 그 안).
    public func isExcluded(_ url: URL) -> Bool {
        let path = Self.normalized(url)
        return paths.contains { Self.contains($0, path) }
    }
}
