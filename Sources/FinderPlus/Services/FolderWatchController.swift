import Foundation
import FinderPlusCore

/// 탐색 화면 하나가 보고 있는 폴더들을 지켜본다("실시간 갱신"). 폴더마다 `DirectoryWatcher` 하나를 두고,
/// 지켜볼 폴더가 바뀌면 새로 생긴 것만 시작하고 빠진 것만 멈춘다. 변경은 메인 스레드로 `onChange`에 온다.
///
/// FSEvents가 오지 않는 볼륨(일부 네트워크 볼륨)에서는 아무것도 오지 않는다. 그때는 파일 작업 뒤 다시 읽기가 대신한다.
final class FolderWatchController {
    var onChange: ((URL, DirectoryWatcher.Change) -> Void)?

    private var watchers: [String: DirectoryWatcher] = [:]

    deinit {
        watchers.values.forEach { $0.cancel() }
    }

    /// 지금 지켜보는 폴더들(정렬된 경로). 스냅샷 시나리오가 확인하는 데 쓴다.
    var watchedPaths: [String] {
        watchers.values.map(\.directory.path).sorted()
    }

    /// 지켜볼 폴더를 이것들로 맞춘다. 빈 배열이면 모두 멈춘다.
    func watch(_ folders: [URL]) {
        var wanted: [String: URL] = [:]
        for folder in folders {
            wanted[ItemListDiff.key(for: folder)] = folder
        }
        for (key, watcher) in watchers where wanted[key] == nil {
            watcher.cancel()
            watchers[key] = nil
        }
        for (key, folder) in wanted where watchers[key] == nil {
            watchers[key] = DirectoryWatcher(directory: folder) { [weak self] change in
                self?.onChange?(folder, change)
            }
        }
    }
}
