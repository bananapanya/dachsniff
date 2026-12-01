import Foundation

/// 폴더별 보기 설정 기억("폴더별 보기 기억").
///
/// 항목이 없는 폴더는 전역 기본 설정을 쓴다. 폴더 키는 표준화한 경로(NFC)다.
/// 항목이 `limit`개를 넘으면 가장 오래 쓰지 않은 폴더부터 버린다.
/// 변경은 바로 JSON 파일에 원자적으로 쓴다. 파일이 없거나 깨졌으면 기본값으로 시작한다.
/// 스레드 안전하지 않다. 메인 스레드에서만 쓴다.
public final class ViewModeStore {
    public static let defaultLimit = 500

    private struct Entry: Codable {
        var path: String
        var settings: ViewSettings
    }

    /// 항목 하나가 깨져도 파일 전체를 버리지 않기 위한 수용용 타입.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    private struct FileContents: Codable {
        var version = 1
        var defaultSettings: ViewSettings
        /// 오래 쓰지 않은 것이 앞, 최근에 쓴 것이 뒤.
        var folders: [Entry]

        init(defaultSettings: ViewSettings, folders: [Entry]) {
            self.defaultSettings = defaultSettings
            self.folders = folders
        }

        private enum CodingKeys: String, CodingKey { case version, defaultSettings, folders }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            defaultSettings = (try? container.decode(ViewSettings.self, forKey: .defaultSettings)) ?? .standard
            let raw = (try? container.decode([Lossy<Entry>].self, forKey: .folders)) ?? []
            folders = raw.compactMap(\.value)
        }
    }

    private let fileURL: URL
    private let limit: Int
    private var entries: [Entry] = []
    /// 경로 → `entries` 위치. 순서가 바뀔 때마다 다시 만든다(항목 수가 작다).
    private var index: [String: Int] = [:]
    public private(set) var defaultSettings: ViewSettings = .standard
    /// 만들 때 저장 파일을 읽었는지. 없었으면(처음 실행) 이전 설정을 옮겨 올 수 있다.
    public private(set) var loadedSavedFile = false

    public init(fileURL: URL, limit: Int = ViewModeStore.defaultLimit) {
        self.fileURL = fileURL
        self.limit = max(limit, 1)
        load()
    }

    // MARK: - 조회

    /// 폴더에 기억된 설정이 없으면 전역 기본 설정.
    public func settings(for folder: URL) -> ViewSettings {
        guard let position = index[Self.key(for: folder)] else { return defaultSettings }
        return entries[position].settings
    }

    public func hasSettings(for folder: URL) -> Bool {
        index[Self.key(for: folder)] != nil
    }

    /// 기억된 폴더 수.
    public var folderCount: Int { entries.count }

    // MARK: - 변경

    /// 폴더의 설정을 기억하고, 그 폴더를 가장 최근에 쓴 것으로 올린다.
    public func setSettings(_ settings: ViewSettings, for folder: URL) {
        let key = Self.key(for: folder)
        if let position = index[key] { entries.remove(at: position) }
        entries.append(Entry(path: key, settings: settings))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
        rebuildIndex()
        save()
    }

    /// 현재 설정(기억이 없으면 기본 설정)을 고쳐서 기억한다.
    public func update(for folder: URL, _ change: (inout ViewSettings) -> Void) {
        var settings = settings(for: folder)
        change(&settings)
        setSettings(settings, for: folder)
    }

    /// 폴더를 열었다는 표시. 기억된 폴더만 최근으로 올리며, 파일에는 다음 변경 때 반영된다
    /// (폴더를 열 때마다 쓰지 않기 위해서).
    public func markUsed(_ folder: URL) {
        guard let position = index[Self.key(for: folder)], position != entries.count - 1 else { return }
        entries.append(entries.remove(at: position))
        rebuildIndex()
    }

    /// "기본값으로 사용": 폴더의 현재 설정을 전역 기본 설정으로 삼는다.
    /// 기억이 없는 모든 폴더가 이 설정을 따르게 된다. 다른 폴더의 기억은 그대로 둔다.
    public func useAsDefault(from folder: URL) {
        setDefaultSettings(settings(for: folder))
    }

    public func setDefaultSettings(_ settings: ViewSettings) {
        defaultSettings = settings
        save()
    }

    /// 처음 실행(저장 파일이 없었음)일 때만 `initial`을 전역 기본 설정으로 삼고 저장한다.
    /// 이전 버전의 전역 설정(목록 컬럼 구성)을 한 번만 옮겨 오는 데 쓴다. 옮겼으면 true.
    @discardableResult
    public func adoptInitialDefault(_ initial: () -> ViewSettings?) -> Bool {
        guard !loadedSavedFile, let settings = initial() else { return false }
        loadedSavedFile = true
        setDefaultSettings(settings)
        return true
    }

    /// 이 폴더의 기억을 지워 전역 기본 설정을 따르게 한다.
    public func reset(_ folder: URL) {
        guard let position = index[Self.key(for: folder)] else { return }
        entries.remove(at: position)
        rebuildIndex()
        save()
    }

    // MARK: - 저장

    private static func key(for folder: URL) -> String {
        folder.standardizedFileURL.path.precomposedStringWithCanonicalMapping
    }

    private func rebuildIndex() {
        index = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.path, $0) })
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let contents = try? JSONDecoder().decode(FileContents.self, from: data) else { return }
        loadedSavedFile = true
        defaultSettings = contents.defaultSettings
        // 같은 경로가 겹치면 뒤의 것(더 최근)을 남긴다.
        var seen = Set<String>()
        let unique = contents.folders.reversed().filter { seen.insert($0.path).inserted }
        entries = Array(unique.reversed().suffix(limit))
        rebuildIndex()
    }

    private func save() {
        let contents = FileContents(defaultSettings: defaultSettings, folders: entries)
        guard let data = try? JSONEncoder().encode(contents) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
