import Foundation

/// 열기가 멈췄다가 나중에 열린 폴더 하나의 아래를 혼자 읽어 넣는다(떼어 낸 작업자 스레드에서 돈다).
///
/// 본 색인이 이미 끝났을 수 있으므로 넣기 전에 그 ID가 아직 같은 경로인지 확인하고(그 사이 지워지면 ID가
/// 다른 항목에 다시 쓰인다), 갱신기가 먼저 넣은 항목과 겹치지 않게 이름으로 맞춰 넣는다.
struct IndexLateTraversal {
    let builder: IndexBuilder

    /// `first`가 nil이면 그 폴더부터 읽는다(미뤄 둔 형제).
    func finish(_ root: IndexBuildRun.Item, first: Result<DirectoryListing, DirectoryScanner.Failure>?) {
        var entries = 0
        var denied = false
        var pending: [(IndexBuildRun.Item, Result<DirectoryListing, DirectoryScanner.Failure>?)] = [(root, first)]
        while let (item, known) = pending.popLast() {
            if builder.isCancelled { break }
            let result = known ?? builder.lister(item.path)
            guard case .success(var listing) = result else {
                if item.path == root.path, case .failure(.permissionDenied) = result { denied = true }
                continue
            }
            let childPaths = builder.filterExcluded(&listing, parentPath: item.path)
            let ids: [IndexStore.ID] = builder.index.write { store in
                guard store.isLive(item.id), store.path(of: item.id) == item.path else { return [] }
                return store.insertMerging(listing, parent: item.id)
            }
            entries += ids.count
            for (position, entry) in listing.items.enumerated() where position < ids.count && builder.descends(into: entry) {
                if let path = childPaths[position] { pending.append(((ids[position], path), nil)) }
            }
        }
        builder.blockedDirectories.remove(root.path)
        builder.onLateDirectory?(IndexBuilder.LateDirectory(path: root.path, entries: entries, denied: denied))
    }
}
