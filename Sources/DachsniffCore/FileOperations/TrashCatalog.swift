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
    }

    private let defaults: UserDefaults
    private let key = "trashOrigins.v1"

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
        var entries = origins
        for (path, origin) in updates { entries[path] = origin }
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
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
        let known = origins
        var seen = Set<String>()
        for root in roots where seen.insert(ItemListDiff.key(for: root)).inserted {
            do {
                let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                guard FileSystemPrimitives.isDirectory(root), let rootID = FileItemIdentity(root) else {
                    throw FileOperationError(.itemChanged, url: root)
                }
                for url in urls where ![".DS_Store", ".localized"].contains(url.lastPathComponent) {
                    guard let id = FileItemIdentity(url) else { continue }
                    let original = known[ItemListDiff.key(for: url)].flatMap { $0.identity == id ? $0.original : nil }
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
