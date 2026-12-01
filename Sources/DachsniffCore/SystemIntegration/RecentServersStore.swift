import Foundation

/// 최근에 연결한 서버 주소 목록(최근 것이 앞). 주입받은 위치에 JSON으로 저장한다.
///
/// - 비밀번호는 저장하지 않는다(`ServerAddress.storableString`만 넣는다).
/// - 같은 주소(대소문자 무시)는 하나만 두고 맨 앞으로 올린다. `maxCount`를 넘으면 오래된 것부터 버린다.
/// - 파일이 없거나 깨졌으면 빈 목록으로 시작한다. 읽은 항목 중 올바르지 않은 주소는 버린다.
/// - 스레드 안전하지 않다. 메인 스레드에서만 쓴다.
public final class RecentServersStore {
    public private(set) var items: [String]

    /// 마지막 저장 실패. 저장에 실패해도 메모리의 목록은 그대로 쓴다.
    public private(set) var lastSaveError: Error?

    private let fileURL: URL
    private let maxCount: Int
    private let observers = ObserverList<[String]>()

    private struct Snapshot: Codable {
        var version = 1
        var servers: [String]
    }

    public init(fileURL: URL, maxCount: Int = 10) {
        self.fileURL = fileURL
        self.maxCount = max(1, maxCount)
        items = Self.load(from: fileURL, limit: self.maxCount)
    }

    /// 주소를 맨 앞에 넣는다.
    public func record(_ address: ServerAddress) {
        let text = address.storableString
        items.removeAll { Self.key($0) == Self.key(text) }
        items.insert(text, at: 0)
        if items.count > maxCount { items.removeLast(items.count - maxCount) }
        didChange()
    }

    @discardableResult
    public func remove(_ text: String) -> Bool {
        let before = items.count
        items.removeAll { Self.key($0) == Self.key(text) }
        guard items.count != before else { return false }
        didChange()
        return true
    }

    public func clear() {
        guard !items.isEmpty else { return }
        items.removeAll()
        didChange()
    }

    /// 목록이 바뀔 때마다 새 목록으로 불린다. 반환값을 들고 있는 동안만 불린다.
    public func observe(_ handler: @escaping ([String]) -> Void) -> Observation {
        observers.add(handler)
    }

    // MARK: - 저장

    private func didChange() {
        save()
        observers.notify(items)
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Snapshot(servers: items))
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

    private static func load(from fileURL: URL, limit: Int) -> [String] {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for text in snapshot.servers {
            guard let address = try? ServerAddress(parsing: text) else { continue }
            let normalized = address.storableString
            if seen.insert(key(normalized)).inserted { result.append(normalized) }
        }
        return Array(result.prefix(limit))
    }

    private static func key(_ text: String) -> String {
        text.lowercased()
    }
}
