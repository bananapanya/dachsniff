import Foundation
import DachsniffCore

extension BrowserColumn {
    /// 폴더가 바뀌었을 때. 이미 읽는 중이면 끊지 않고 끝난 뒤 한 번 더 읽는다.
    /// 끊고 다시 시작하면 계속 바뀌는 큰 폴더는 끝내 읽지 못한다.
    func refresh(using loader: @escaping Loader, includeHidden: Bool) {
        if loading != nil, loadingIncludesHidden == includeHidden {
            reloadsAfterLoad = true
        } else {
            load(using: loader, includeHidden: includeHidden)
        }
    }

    func load(using loader: @escaping Loader, includeHidden: Bool) {
        if isLoaded { pendingSelection = selectedItems.map(\.url) }
        loading?.cancel()
        let token = SearchCancellation()
        loading = token
        loadingIncludesHidden = includeHidden
        reloadsAfterLoad = false
        let directory = self.directory
        let sort = self.sort
        let started = ProcessInfo.processInfo.systemUptime
        // 컬럼 줄이 만들어지고 다음 폴더의 선택이 지정된 뒤 숨김 항목도 함께 조회한다.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.loading === token else { return }
            let selection = self.pendingSelection
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result {
                    let items = try loader(directory, includeHidden, token)
                    guard !token.isCancelled else { return items }
                    let shown = includeHidden ? items : Self.includingHiddenItems(items, selection: selection, directory: directory)
                    // 메인 스레드의 정렬은 이미 정렬된 목록을 확인만 하게 한다.
                    return FileItemSorter.sorted(shown, by: sort.key, ascending: sort.ascending)
                }
                guard !token.isCancelled else { return }
                DispatchQueue.main.async {
                    guard let self, self.loading === token else { return }
                    self.loading = nil
                    self.apply(result)
                    guard self.reloadsAfterLoad else { return }
                    self.reloadsAfterLoad = false
                    let pause = BrowserViewController.pauseBeforeReload(after: started)
                    DispatchQueue.main.asyncAfter(deadline: .now() + pause) { [weak self] in
                        self?.refresh(using: loader, includeHidden: includeHidden)
                    }
                }
            }
        }
    }

    /// 다음 컬럼이 숨김 폴더라면 그 항목만 보충한다. 폴더 전체의 경로 집합을 만들지 않는다.
    private static func includingHiddenItems(_ items: [FileItem], selection: [URL], directory: URL) -> [FileItem] {
        guard !selection.isEmpty else { return items }
        var missing = Set(selection.lazy.map(key))
        for item in items {
            missing.remove(key(item.url))
            if missing.isEmpty { return items }
        }
        let parent = key(directory)
        let extra = selection.compactMap { url -> FileItem? in
            guard missing.contains(key(url)), key(url.deletingLastPathComponent()) == parent else { return nil }
            return DirectoryLoader().item(at: url)
        }
        return extra.isEmpty ? items : items + extra
    }
}
