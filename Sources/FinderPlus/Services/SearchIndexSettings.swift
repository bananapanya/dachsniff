import Foundation

/// 퀵서치 색인 설정(사용자가 추가한 제외 폴더). UserDefaults에 저장한다.
struct SearchIndexSettings {
    private enum Key {
        static let excludedFolders = "searchIndexExcludedFolders"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppStorage.defaults) {
        self.defaults = defaults
    }

    /// 사용자가 추가한 제외 폴더의 실제 경로(심볼릭 링크를 푼 형태). 정렬·중복 제거된 상태로 둔다.
    var excludedFolders: [String] {
        get { defaults.stringArray(forKey: Key.excludedFolders) ?? [] }
        nonmutating set { defaults.set(Array(Set(newValue)).sorted(), forKey: Key.excludedFolders) }
    }
}
