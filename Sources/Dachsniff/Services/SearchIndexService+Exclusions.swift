import Foundation
import DachsniffCore

// MARK: - 제외 폴더

extension SearchIndexService {
    /// 사용자가 추가한 제외 폴더(엔진 기본 제외는 빠져 있다).
    var excludedFolders: [URL] {
        settings.excludedFolders
    }

    /// 엔진이 기본으로 빼는 경로(설정 화면에서 보여 주기용).
    var defaultExcludedPaths: [String] {
        IndexExclusions.default.paths.sorted()
    }

    /// 폴더들을 제외 목록에 넣고 다시 색인한다. 모두 이미 제외된 폴더(또는 그 안)면 다시 색인하지 않는다.
    /// 엔진이 비교하는 실제 경로(심볼릭 링크를 푼 형태)를 백그라운드에서 읽어 저장하고, 메인 스레드에서 `completion`을 부른다.
    func addExcludedFolders(_ urls: [URL], completion: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let folders = urls.map { URL(fileURLWithPath: Self.canonicalPath($0), isDirectory: true) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateExclusions { settings in folders.forEach { settings.addExcludedFolder($0) } }
                completion()
            }
        }
    }

    /// `excludedFolders`에 있는 폴더를 제외 목록에서 빼고 다시 색인한다. 없으면 아무 일도 하지 않는다.
    func removeExcludedFolder(_ url: URL) {
        updateExclusions { $0.removeExcludedFolder(url) }
    }

    private func updateExclusions(_ change: (SearchSettingsStore) -> Void) {
        let before = settings.excludedFolders
        change(settings)
        if settings.excludedFolders != before { replaceEngine(deletingSnapshot: true) }
    }
}
