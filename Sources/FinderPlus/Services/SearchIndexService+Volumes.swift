import Foundation
import FinderPlusCore

// MARK: - 볼륨 색인(외장·네트워크 볼륨)

extension SearchIndexService {
    /// "외장 볼륨 색인"(시동 디스크가 아닌 로컬 볼륨). 바꾸면 바로 볼륨을 넣거나 뺀다(기본 색인은 그대로).
    var indexesExternalVolumes: Bool {
        get { settings.indexesExternalVolumes }
        set {
            settings.indexesExternalVolumes = newValue
            volumeSync.refresh()
        }
    }

    /// "네트워크 볼륨 색인". 바꾸면 바로 볼륨을 넣거나 뺀다.
    var indexesNetworkVolumes: Bool {
        get { settings.indexesNetworkVolumes }
        set {
            settings.indexesNetworkVolumes = newValue
            volumeSync.refresh()
        }
    }

    /// 지금 엔진에 준 볼륨 루트(확인용). 엔진이 실제로 든 것은 `status.volumeRoots`.
    var requestedVolumeRoots: [String] {
        volumeSync.requestedRoots
    }

    /// 볼륨 루트의 표시 이름(볼륨 목록의 이름, 없으면 경로의 마지막 성분).
    func volumeDisplayName(forPath path: String) -> String {
        volumeSync.displayName(forPath: path)
    }

    /// 볼륨을 꺼내기 직전에 부른다. 그 볼륨을 색인에서 빼고 색인 작업이 놓기를 최대 `timeout`초 기다린다.
    /// 해제될 때까지 다시 넣지 않는다. 다 놓았으면 true. 아무 스레드에서나 부를 수 있다(기다리므로 메인 스레드는 피한다).
    @discardableResult
    func releaseVolume(_ url: URL, timeout: TimeInterval) -> Bool {
        volumeSync.release(url.path, timeout: timeout)
    }

    /// `releaseVolume`을 백그라운드에서 하고 결과를 메인 스레드로 준다. 메인 스레드에서 부른다.
    func releaseVolume(_ url: URL, timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let released = releaseVolume(url, timeout: timeout)
            DispatchQueue.main.async { completion(released) }
        }
    }

    /// 꺼내기가 실패해 볼륨이 남았다. 다시 색인에 넣는다. 메인 스레드에서 부른다.
    func cancelVolumeRelease(_ url: URL) {
        volumeSync.cancelRelease(url.path)
    }
}
