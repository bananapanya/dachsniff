import AppKit
import DachsniffCore
import UniformTypeIdentifiers

/// 폴더의 표시 이름·아이콘·존재 여부를 백그라운드에서 읽어 두는 앱 공용 캐시.
///
/// 개인정보 보호 동의를 기다리는 폴더(데스크탑·문서·다운로드)나 응답 없는 네트워크 볼륨에서는
/// `displayName(atPath:)`·`icon(forFile:)`·`fileExists`가 1분 넘게 멈춘다. 메인 스레드에서는 부르지 않고
/// 여기서 캐시를 보고, 없으면 자리 표시(마지막 경로 요소, 일반 폴더 아이콘)를 쓴 뒤 읽힌 다음 다시 그린다.
/// 경로마다 읽기는 하나만 돈다(`BackgroundValueCache`). 메인 스레드에서만 쓴다.
final class FolderDisplayCache {
    static let shared = FolderDisplayCache()

    struct Info: Equatable {
        let name: String
        /// 폴더(또는 폴더로 가는 링크)가 있는지.
        let exists: Bool
        let icon: NSImage
        let checkedAt = ProcessInfo.processInfo.systemUptime

        /// 다시 그릴 필요가 있는지만 본다. 아이콘은 읽을 때마다 새 객체라 비교하지 않는다.
        static func == (lhs: Info, rhs: Info) -> Bool {
            lhs.name == rhs.name && lhs.exists == rhs.exists
        }
    }

    /// 스냅샷 모드에서 그리기 전에 읽기를 기다리는 한도(초). 멈춘 폴더 때문에 찍기가 늦어지지 않게 짧게 둔다.
    static let snapshotWaitLimit: TimeInterval = 1

    private let cache: BackgroundValueCache<String, Info>
    private let observers = ObserverList<String>()

    init(resolve: @escaping (String) -> Info = FolderDisplayCache.read) {
        cache = BackgroundValueCache(resolve: resolve)
        cache.onChange = { [weak self] path in self?.observers.notify(path) }
    }

    /// 경로의 정보가 처음 읽혔거나 바뀌었을 때 메인 스레드에서 불린다. 반환값을 들고 있는 동안만 불린다.
    func observe(_ handler: @escaping (String) -> Void) -> Observation {
        observers.add(handler)
    }

    /// 캐시된 정보. 없으면 nil을 돌려주고 읽기를 시작한다.
    func info(for url: URL) -> Info? {
        let path = Self.key(url)
        if let info = cache.value(for: path) { return info }
        cache.request(path)
        return nil
    }

    /// 첫 조회가 늦어도 단축키를 막지 않는다. 메뉴 검사 때마다 같은 경로를 읽지 않고 오래된 값만 갱신한다.
    func existsForMenu(_ url: URL) -> Bool {
        guard let info = info(for: url) else { return true }
        if ProcessInfo.processInfo.systemUptime - info.checkedAt >= 5 { cache.refresh(Self.key(url)) }
        return info.exists
    }

    /// 표시 이름. 아직 읽지 않았으면 마지막 경로 요소를 돌려주고 읽기를 시작한다(읽히면 `observe`로 알린다).
    func name(for url: URL) -> String {
        prefetch([url])
        return info(for: url)?.name ?? Self.placeholderName(for: url)
    }

    /// 아이콘. 아직 읽지 않았으면 일반 폴더 아이콘.
    func icon(for url: URL) -> NSImage {
        prefetch([url])
        return info(for: url)?.icon ?? Self.placeholderIcon
    }

    /// `observe`가 넘긴 경로가 `url`의 것인지.
    static func matches(_ path: String, _ url: URL) -> Bool {
        key(url) == path
    }

    /// 읽기 전에 쓰는 이름. 디스크를 묻지 않는다.
    static func placeholderName(for url: URL) -> String {
        url.lastPathComponent
    }

    /// 아직 없는 정보를 읽기 시작한다. 스냅샷 모드에서는 결과가 일정하게 찍히도록 읽기를 짧게(`snapshotWaitLimit`)
    /// 기다린다. 한 번 기다려 준 경로(멈춘 폴더)는 다시 기다리지 않아 다시 그릴 때마다 늦어지지 않는다.
    func prefetch(_ urls: [URL]) {
        let paths = urls.map(Self.key)
        paths.forEach { cache.request($0) }
        guard DebugSnapshot.isActive else { return }
        let waiting = paths.filter { cache.isPending($0) && !waitedPaths.contains($0) }
        guard !waiting.isEmpty else { return }
        waitedPaths.formUnion(waiting)
        cache.wait(for: waiting, timeout: Self.snapshotWaitLimit)
    }

    /// 캐시에 있어도 다시 읽는다(앱으로 돌아왔을 때 폴더가 사라졌거나 다시 생겼는지). 끝나면 바뀐 것만 알린다.
    func refresh(_ urls: [URL]) {
        urls.forEach { cache.refresh(Self.key($0)) }
    }

    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    private var waitedPaths: Set<String> = []

    /// 백그라운드에서 부른다. 멈출 수 있다.
    private static func read(_ path: String) -> Info {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        guard exists else {
            return Info(name: (path as NSString).lastPathComponent, exists: false, icon: placeholderIcon)
        }
        return Info(name: FileManager.default.displayName(atPath: path), exists: true, icon: NSWorkspace.shared.icon(forFile: path))
    }

    /// 읽기 전이나 사라진 폴더에 쓰는 일반 폴더 아이콘. 경로를 묻지 않으므로 멈추지 않는다.
    static let placeholderIcon: NSImage = NSWorkspace.shared.icon(for: .folder)
}
