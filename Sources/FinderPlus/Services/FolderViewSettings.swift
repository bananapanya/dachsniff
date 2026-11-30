import Foundation
import FinderPlusCore

/// 앱에 하나인 "폴더별 보기 기억". `ViewModeStore`(`view-settings.json`)를 모든 탭이 같이 쓴다.
///
/// - 폴더에 기억이 없으면 전역 기본 설정을 쓴다.
/// - 바뀌면 `didChangeNotification`을 보낸다. 같은 폴더를 보는 다른 탭이 새 설정을 다시 읽는다.
/// - 슬라이더·컬럼 너비처럼 잇따르는 변경은 메모리에 먼저 반영하고 파일에는 잠시 뒤 한 번 쓴다(`flush`로 바로 쓴다).
/// - 처음 실행이면 2단계의 전역 목록 컬럼 구성(`ColumnLayoutStore`)을 기본 설정으로 한 번 옮겨 온다.
/// 메인 스레드에서만 쓴다.
final class FolderViewSettings {
    static let didChangeNotification = Notification.Name("local.finderplus.FolderViewSettings.didChange")

    static let shared = FolderViewSettings(
        fileURL: AppStorage.fileURL("view-settings.json"), legacyDefaults: AppStorage.defaults)

    private let store: ViewModeStore
    /// 아직 파일에 쓰지 않은 폴더 설정(키: `ItemListDiff.key`).
    private var pending: [String: (folder: URL, settings: ViewSettings)] = [:]
    private let writer = Debouncer(delay: 0.4)

    init(fileURL: URL, legacyDefaults: UserDefaults?) {
        store = ViewModeStore(fileURL: fileURL)
        guard let legacyDefaults else { return }
        store.adoptInitialDefault {
            let legacy = ColumnLayoutStore(defaults: legacyDefaults)
            guard legacyDefaults.data(forKey: "listColumnLayout") != nil else { return nil }
            let layout = legacy.load()
            var settings = ViewSettings()
            settings.listColumns = layout
            settings.setSort(layout.sortKey, ascending: layout.sortAscending)
            return settings
        }
    }

    // MARK: - 조회

    func settings(for folder: URL) -> ViewSettings {
        pending[ItemListDiff.key(for: folder)]?.settings ?? store.settings(for: folder)
    }

    var defaultSettings: ViewSettings { store.defaultSettings }

    func hasSettings(for folder: URL) -> Bool {
        pending[ItemListDiff.key(for: folder)] != nil || store.hasSettings(for: folder)
    }

    /// 폴더를 열었다는 표시(오래 쓰지 않은 기억부터 버리는 순서에 쓴다).
    func noteVisited(_ folder: URL) {
        store.markUsed(folder)
    }

    // MARK: - 변경

    /// 폴더의 설정을 기억한다.
    func set(_ settings: ViewSettings, for folder: URL) {
        guard settings != self.settings(for: folder) || !hasSettings(for: folder) else { return }
        pending[ItemListDiff.key(for: folder)] = (folder, settings)
        writer.schedule { [weak self] in self?.flush() }
        notify()
    }

    /// "기본값으로 사용": 이 설정을 기억이 없는 모든 폴더의 기본으로 삼는다.
    func useAsDefault(_ settings: ViewSettings) {
        flush()
        store.setDefaultSettings(settings)
        notify()
    }

    /// "이 폴더 초기화": 이 폴더의 기억을 지워 기본 설정을 따르게 한다.
    func reset(_ folder: URL) {
        pending[ItemListDiff.key(for: folder)] = nil
        flush()
        store.reset(folder)
        notify()
    }

    /// 미뤄 둔 변경을 파일에 쓴다(종료할 때도 부른다).
    func flush() {
        writer.cancel()
        let entries = pending.values
        pending = [:]
        for entry in entries {
            store.setSettings(entry.settings, for: entry.folder)
        }
    }

    private func notify() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}
