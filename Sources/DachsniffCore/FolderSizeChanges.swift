import Foundation

/// 앱의 폴더 크기 서비스가 붙은 뒤에만 기록한다. 잠금은 FileIndex가 맡는다.
/// 짧은 시간에 너무 많은 경로가 바뀌면 목록 전체를 한 번 갱신한다.
final class FolderSizeChanges {
    private var changed: Set<IndexStore.ID>? = []

    func insert(_ id: IndexStore.ID) {
        guard id != IndexStore.none else { return }
        changed?.insert(id)
        if (changed?.count ?? 0) > 1_024 { invalidateAll() }
    }

    func invalidateAll() { changed = nil }

    func take(in store: IndexStore) -> Set<String>? {
        defer { changed = [] }
        guard let changed else { return nil }
        var paths = Set<String>()
        for id in changed where store.isLive(id) && store.entryFlags(id).contains(.directory) {
            paths.insert(store.path(of: id))
        }
        return paths
    }
}

extension FileIndex {
    /// 한 서비스가 읽고 여러 화면에 나눠 준다. nil은 최초 구독 또는 전체 갱신, 빈 집합은 변경 없음.
    /// 색인에 쓰기 잠금을 잠깐 잡으므로 백그라운드에서 호출한다.
    public func takeFolderSizeChanges() -> Set<String>? {
        lock.write {
            guard let changes = store.sizeChanges else {
                store.sizeChanges = FolderSizeChanges()
                return nil
            }
            return changes.take(in: store)
        }
    }
}
