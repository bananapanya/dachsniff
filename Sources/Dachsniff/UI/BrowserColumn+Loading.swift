import Foundation
import DachsniffCore

extension BrowserColumn {
    func load(using loader: @escaping Loader, includeHidden: Bool) {
        if isLoaded { pendingSelection = selectedItems.map(\.url) }
        loading?.cancel()
        let token = SearchCancellation()
        loading = token
        let directory = self.directory
        // 컬럼 줄이 만들어지고 다음 폴더의 선택이 지정된 뒤 숨김 항목도 함께 조회한다.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.loading === token else { return }
            let selection = self.pendingSelection
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result {
                    let items = try loader(directory, includeHidden, token)
                    guard !includeHidden, !token.isCancelled else { return items }
                    return Self.includingHiddenItems(items, selection: selection, directory: directory)
                }
                guard !token.isCancelled else { return }
                DispatchQueue.main.async {
                    guard let self, self.loading === token else { return }
                    self.loading = nil
                    self.apply(result)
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
