import Foundation

/// 퀵서치 색인 설정: 뺄 폴더 목록과 볼륨 색인 켜기(`VolumeIndexPolicy`). 저장 위치(UserDefaults)를 주입받는다.
///
/// 경로는 표준화(`..`·끝 `/` 정리, `/tmp` → `/private/tmp`)해서 색인이 비교하는 형태로 저장한다. 이미 제외된 폴더 안의
/// 폴더는 추가하지 않고, 상위 폴더를 추가하면 그 안에 있던 항목은 정리한다. 조회는 폴더 경계로 비교한다(`/a/b`는 `/a/bc`를
/// 포함하지 않는다).
public final class SearchSettingsStore {
    private static let key = "search.excludedFolders"
    private static let externalVolumesKey = "search.indexesExternalVolumes"
    private static let networkVolumesKey = "search.indexesNetworkVolumes"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// `standardizedFileURL`은 있는 폴더에서 `/private`를 떼어 색인의 실제 경로와 달라지므로 쓰지 않는다.
    private static func normalized(_ url: URL) -> String {
        let path = url.standardized.path.precomposedStringWithCanonicalMapping
        return ["/tmp", "/var", "/etc"].contains { contains($0, path) } ? "/private" + path : path
    }

    private static func contains(_ parent: String, _ child: String) -> Bool {
        child == parent || child.hasPrefix(parent == "/" ? "/" : parent + "/")
    }

    /// 제외한 폴더, 경로 순.
    public var excludedFolders: [URL] {
        paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private var paths: [String] {
        (defaults.stringArray(forKey: Self.key) ?? [])
            .map { Self.normalized(URL(fileURLWithPath: $0, isDirectory: true)) }.sorted()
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

    /// 예전 저장 위치(같은 UserDefaults의 `legacyKey`, 경로 문자열 배열)에 있던 제외 폴더를 이 저장소로 옮기고
    /// 예전 키를 지운다. 4단계의 색인 설정(`searchIndexExcludedFolders`)을 하나로 합치려고 둔다. 옮긴 수를 돌려준다.
    @discardableResult
    public func migrateLegacyFolders(fromKey legacyKey: String) -> Int {
        guard let legacy = defaults.stringArray(forKey: legacyKey) else { return 0 }
        let moved = legacy.filter { addExcludedFolder(URL(fileURLWithPath: $0, isDirectory: true)) }.count
        defaults.removeObject(forKey: legacyKey)
        return moved
    }

    /// 색인에서 빼야 하는 경로인가(제외 폴더 자신이거나 그 안).
    public func isExcluded(_ url: URL) -> Bool {
        let path = Self.normalized(url)
        return paths.contains { Self.contains($0, path) }
    }

    // MARK: - 볼륨

    /// "외장 볼륨 색인": 시동 디스크가 아닌 로컬 볼륨을 색인한다. 기본 켬.
    public var indexesExternalVolumes: Bool {
        get { defaults.object(forKey: Self.externalVolumesKey) as? Bool ?? VolumeIndexPolicy().indexesExternalVolumes }
        set { defaults.set(newValue, forKey: Self.externalVolumesKey) }
    }

    /// "네트워크 볼륨 색인": 연결된 네트워크 볼륨을 색인한다. 기본 끔.
    public var indexesNetworkVolumes: Bool {
        get { defaults.object(forKey: Self.networkVolumesKey) as? Bool ?? VolumeIndexPolicy().indexesNetworkVolumes }
        set { defaults.set(newValue, forKey: Self.networkVolumesKey) }
    }

    /// 두 켜기를 묶은 정책.
    public var volumeIndexPolicy: VolumeIndexPolicy {
        VolumeIndexPolicy(indexesExternalVolumes: indexesExternalVolumes, indexesNetworkVolumes: indexesNetworkVolumes)
    }
}
