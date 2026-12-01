import Foundation

/// 사이드바 즐겨찾기 폴더의 순서 있는 목록. 주입받은 위치에 JSON으로 저장한다.
///
/// - 파일이 없으면(첫 실행) 디스크에 있는 기본 폴더로 시작한다.
/// - 파일이 깨졌으면 기본 폴더로 시작하고, 다음 변경 때 덮어쓴다.
/// - 저장된 폴더가 나중에 사라져도 목록에는 남긴다(표시는 UI가 정한다).
/// - 스레드 안전하지 않다. 메인 스레드에서만 쓴다.
public final class FavoritesStore {
    /// 즐겨찾기 폴더. 표준화된 파일 URL이다.
    public private(set) var items: [URL]

    /// 마지막 저장 실패. 저장에 실패해도 메모리의 목록은 그대로 쓴다.
    public private(set) var lastSaveError: Error?

    private let fileURL: URL
    private let observers = ObserverList<[URL]>()

    private struct Snapshot: Codable {
        var version = 1
        var paths: [String]
    }

    /// - Parameters:
    ///   - fileURL: 저장 파일 위치. 앱에서는 `AppStorage.fileURL("favorites.json")`.
    ///   - defaults: 저장 파일이 없거나 깨졌을 때 쓸 기본 폴더. 실제로 있는 폴더만 넣는다.
    ///     패키지 검사는 하지 않는다: 기본 폴더는 패키지가 아니고, 그 검사(`isPackageKey`)는 개인정보 보호 동의를
    ///     기다리는 폴더(데스크탑·문서·다운로드)에서 1분 넘게 멈춰 앱 시작을 막는다.
    public init(fileURL: URL, defaults: [URL] = FavoritesStore.standardDefaults()) {
        self.fileURL = fileURL
        items = Self.load(from: fileURL) ?? Self.unique(defaults.filter(Self.isExistingDirectory))
    }

    /// Finder의 기본 즐겨찾기: 홈, 데스크탑, 문서, 다운로드, 응용 프로그램.
    public static func standardDefaults(fileManager: FileManager = .default) -> [URL] {
        let userFolders: [FileManager.SearchPathDirectory] = [.desktopDirectory, .documentDirectory, .downloadsDirectory]
        let home = fileManager.homeDirectoryForCurrentUser
        let folders = userFolders.compactMap { fileManager.urls(for: $0, in: .userDomainMask).first }
        let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
        return [home] + folders + [applications]
    }

    // MARK: - 조회

    public func contains(_ url: URL) -> Bool {
        index(of: url) != nil
    }

    /// 표준화된 경로가 같은 항목의 위치.
    public func index(of url: URL) -> Int? {
        let path = Self.key(url)
        return items.firstIndex { Self.key($0) == path }
    }

    /// 즐겨찾기에 넣을 수 있는 폴더인지. 이미 있는 항목이면 false.
    public func canAdd(_ url: URL) -> Bool {
        Self.isAddable(url) && !contains(url)
    }

    // MARK: - 변경

    /// 폴더를 `index` 위치(없으면 끝)에 넣는다. 폴더가 아니거나 이미 있으면 넣지 않고 false.
    @discardableResult
    public func add(_ url: URL, at index: Int? = nil) -> Bool {
        guard canAdd(url) else { return false }
        let position = min(max(index ?? items.count, 0), items.count)
        items.insert(Self.normalized(url), at: position)
        didChange()
        return true
    }

    @discardableResult
    public func remove(_ url: URL) -> Bool {
        guard let index = index(of: url) else { return false }
        items.remove(at: index)
        didChange()
        return true
    }

    /// `source`의 항목을 옮긴다. `destination`은 옮기기 전 목록 기준의 삽입 위치(0...count)다.
    /// 끌어다 놓기에서 받는 위치를 그대로 넘기면 된다.
    @discardableResult
    public func move(from source: Int, to destination: Int) -> Bool {
        guard items.indices.contains(source), (0...items.count).contains(destination) else { return false }
        let target = destination > source ? destination - 1 : destination
        guard target != source else { return false }
        let item = items.remove(at: source)
        items.insert(item, at: target)
        didChange()
        return true
    }

    /// 목록이 바뀔 때마다 새 목록으로 불린다. 반환값을 들고 있는 동안만 불린다.
    public func observe(_ handler: @escaping ([URL]) -> Void) -> Observation {
        observers.add(handler)
    }

    // MARK: - 저장

    private func didChange() {
        save()
        observers.notify(items)
    }

    private func save() {
        do {
            let snapshot = Snapshot(paths: items.map(\.path))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            let data = try encoder.encode(snapshot)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            lastSaveError = nil
        } catch {
            lastSaveError = error
        }
    }

    /// 파일이 없거나 읽을 수 없으면 nil.
    private static func load(from fileURL: URL) -> [URL]? {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        let urls = snapshot.paths
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        return unique(urls)
    }

    // MARK: - 경로 규칙

    private static func normalized(_ url: URL) -> URL {
        URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true)
    }

    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    private static func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { seen.insert(key($0)).inserted }.map(normalized)
    }

    /// 안으로 들어갈 수 있는 폴더만 넣는다. `.app` 같은 패키지는 목록에서 파일로 다루므로 뺀다.
    private static func isAddable(_ url: URL) -> Bool {
        guard isExistingDirectory(url) else { return false }
        let resolved = url.resolvingSymlinksInPath()
        let isPackage = (try? resolved.resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
        return !isPackage
    }

    private static func isExistingDirectory(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
