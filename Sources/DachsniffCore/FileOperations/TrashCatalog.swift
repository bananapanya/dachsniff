import Foundation

/// 목록을 읽은 뒤 같은 이름으로 들어온 다른 항목을 지우거나 복원하지 않는다.
public struct TrashEntry: Equatable {
    public let url: URL
    public let originalURL: URL?
    private let root: URL
    private let rootID: FileItemIdentity
    private let id: FileItemIdentity

    fileprivate init(url: URL, root: URL, rootID: FileItemIdentity, id: FileItemIdentity, originalURL: URL?) {
        self.url = url
        self.root = root
        self.rootID = rootID
        self.id = id
        self.originalURL = originalURL
    }

    func validate() throws {
        guard ItemListDiff.key(for: url.deletingLastPathComponent()) == ItemListDiff.key(for: root),
              FileItemIdentity(root) == rootID, FileItemIdentity(url) == id else {
            throw FileOperationError(.itemChanged, url: url)
        }
    }
}

/// macOS가 원래 경로를 공개하지 않는 외부 항목은 사용자가 복원할 폴더를 고른다.
public struct TrashCatalog {
    private struct Origin: Codable {
        let original: URL
        let identity: FileItemIdentity

        /// 디스크 번호(`st_dev`)는 재부팅하거나 다시 연결하면 달라질 수 있어 저장한 값과 비교하지 않는다.
        func matches(_ current: FileItemIdentity) -> Bool { identity.inode == current.inode }
    }

    private let defaults: UserDefaults
    private let key = "trashOrigins.v1"
    /// 기록이 많으면 읽고 쓰는 데 수백 ms가 걸린다. 메인 스레드 대신 여기서 순서대로 한다.
    private static let queue = DispatchQueue(label: "dachsniff.trash-catalog", qos: .userInitiated)
    /// 이보다 쌓이면 휴지통에서 사라진 항목의 기록을 버린다. Finder에서 비운 것은 알림이 오지 않는다.
    private static let pruneThreshold = 200

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private var origins: [String: Origin] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Origin].self, from: data)) ?? [:]
    }

    public func record(_ record: FileOperationRecord) {
        var updates: [String: Origin?] = [:]
        for (index, effect) in record.effects.enumerated() {
            switch effect {
            case .trashed(let original, let trashURL):
                guard let identity = record.identities[index] else { continue }
                updates[ItemListDiff.key(for: trashURL)] = Origin(original: original, identity: identity)
            case .restored(_, let url), .deletedPermanently(let url):
                updates[ItemListDiff.key(for: url)] = .some(nil)
            default: continue
            }
        }
        guard !updates.isEmpty else { return }
        Self.queue.async { [self, updates] in
            var entries = origins
            for (path, origin) in updates { entries[path] = origin }
            save(entries)
            guard entries.count > Self.pruneThreshold else { return }
            // 느린 디스크에서는 확인이 오래 걸린다. 그 사이 앱을 끝내도 기록은 위에서 저장했다.
            let kept = entries.filter { !Self.isGone($0.key, $0.value) }
            if kept.count < entries.count { save(kept) }
        }
    }

    private func save(_ entries: [String: Origin]) {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
    }

    /// 원래 위치를 기억하고 있는 휴지통 항목.
    var recordedPaths: Set<String> { Self.queue.sync { Set(origins.keys) } }

    /// 앞서 부른 `record`가 끝날 때까지 `timeout`초를 넘지 않게 기다린다.
    public static func flush(timeout: TimeInterval) {
        let finished = DispatchSemaphore(value: 0)
        queue.async { finished.signal() }
        _ = finished.wait(timeout: .now() + timeout)
    }

    /// 없는 것이 확인된 항목만 사라진 것으로 본다. 연결이 끊긴 디스크나 읽을 권한이 없는 휴지통의 기록은 남긴다.
    private static func isGone(_ path: String, _ origin: Origin) -> Bool {
        var info = stat()
        if lstat(path, &info) == 0 { return !origin.matches(FileItemIdentity(info)) }
        return errno == ENOENT && FileSystemPrimitives.exists(URL(fileURLWithPath: path).deletingLastPathComponent())
    }

    public func read() -> (items: [TrashEntry], errors: [String]) {
        let manager = FileManager.default
        let volumes = manager.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey],
                                               options: .skipHiddenVolumes) ?? []
        var roots = manager.urls(for: .trashDirectory, in: .userDomainMask)
        roots.append(manager.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true))
        for volume in volumes where (try? volume.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true {
            if let root = try? manager.url(for: .trashDirectory, in: .userDomainMask,
                                           appropriateFor: volume, create: false) {
                roots.append(root)
            }
        }
        return read(roots: roots)
    }

    func read(roots: [URL]) -> (items: [TrashEntry], errors: [String]) {
        var items: [TrashEntry] = []
        var errors: [String] = []
        let known = Self.queue.sync { origins }
        var seen = Set<String>()
        for root in roots where seen.insert(ItemListDiff.key(for: root)).inserted {
            do {
                let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                guard FileSystemPrimitives.isDirectory(root), let rootID = FileItemIdentity(root) else {
                    throw FileOperationError(.itemChanged, url: root)
                }
                for url in urls where ![".DS_Store", ".localized"].contains(url.lastPathComponent) {
                    guard let id = FileItemIdentity(url) else { continue }
                    let original = known[ItemListDiff.key(for: url)].flatMap { $0.matches(id) ? $0.original : nil }
                    items.append(TrashEntry(url: url, root: root, rootID: rootID, id: id, originalURL: original))
                }
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                continue
            } catch { errors.append("\(root.path) · \(error.localizedDescription)") }
        }
        return (items.sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }, errors)
    }
}

extension FileOperationEngine {
    func performPermanentDeletion(_ entries: [TrashEntry]) throws {
        try forEachItem(entries, url: \.url) { entry in
            try entry.validate()
            try fileManager.removeItem(at: entry.url)
            record(.deletedPermanently(entry.url))
            context.addCompleted(items: 1)
        }
    }
}
