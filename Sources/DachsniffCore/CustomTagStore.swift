import Foundation

/// 사용자가 만든 태그 목록. 주입받은 위치에 JSON으로 저장한다.
///
/// 표준 색 태그(`StandardTags.all`)는 넣지 않는다. 메뉴·사이드바는 표준 태그 뒤에 이 목록을 붙여 보여준다.
/// - 파일이 없거나 깨졌으면 빈 목록으로 시작하고, 다음 변경 때 덮어쓴다.
/// - 스레드 안전하지 않다. 메인 스레드에서만 쓴다.
public final class CustomTagStore {
    public private(set) var tags: [FinderTag]

    /// 마지막 저장 실패. 저장에 실패해도 메모리의 목록은 그대로 쓴다.
    public private(set) var lastSaveError: Error?

    private let fileURL: URL
    private let observers = ObserverList<[FinderTag]>()

    private struct Snapshot: Codable {
        var version = 1
        var tags: [FinderTag]
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        tags = Self.load(from: fileURL) ?? []
    }

    public func contains(_ tag: FinderTag) -> Bool {
        tags.contains { $0.isSameTag(as: tag) }
    }

    /// 목록 끝에 더한다. 이름이 비었거나 이미 있거나 표준 태그면 더하지 않고 false.
    @discardableResult
    public func add(_ tag: FinderTag) -> Bool {
        let name = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = FinderTag(name: name, color: tag.color)
        guard !name.isEmpty, !name.contains("\n"), !contains(candidate),
              !StandardTags.all.contains(where: { $0.isSameTag(as: candidate) }) else { return false }
        tags.append(candidate)
        didChange()
        return true
    }

    @discardableResult
    public func remove(_ tag: FinderTag) -> Bool {
        guard let index = tags.firstIndex(where: { $0.isSameTag(as: tag) }) else { return false }
        tags.remove(at: index)
        didChange()
        return true
    }

    /// 사용자가 쓰던 태그를 목록에 기억시킨다. 표준·기존 태그는 무시한다.
    public func remember(_ tags: [FinderTag]) {
        for tag in tags { add(tag) }
    }

    /// 목록이 바뀔 때 불린다. 반환값(토큰)을 들고 있는 동안만 유효하다.
    public func observe(_ handler: @escaping ([FinderTag]) -> Void) -> Observation {
        observers.add(handler)
    }

    // MARK: - 저장

    private func didChange() {
        save()
        observers.notify(tags)
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Snapshot(tags: tags))
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            lastSaveError = nil
        } catch {
            lastSaveError = error
        }
    }

    private static func load(from fileURL: URL) -> [FinderTag]? {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        return snapshot.tags.filter { !$0.name.isEmpty }
    }
}
