import AppKit
import FinderPlusCore

/// 볼륨 마운트·해제·이름 변경을 감지해 현재 볼륨 목록을 알린다.
/// 목록은 백그라운드에서 읽고(네트워크 볼륨은 느릴 수 있다) 메인 스레드에서 반영·알린다.
/// 메인 스레드에서만 쓴다. 앱에 하나만 만들어 창들이 같이 쓴다.
final class VolumeMonitor {
    /// 마지막으로 읽은 볼륨 목록. 처음 읽기가 끝나기 전에는 비어 있다.
    private(set) var volumes: [VolumeInfo] = []

    private let lister: VolumeLister
    private let notificationCenter: NotificationCenter
    private let queue = DispatchQueue(label: "local.finderplus.volume-monitor", qos: .userInitiated)
    private let observers = ObserverList<[VolumeInfo]>()
    private var tokens: [NSObjectProtocol] = []
    private var generation = 0

    init(lister: VolumeLister = VolumeLister(), notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.lister = lister
        self.notificationCenter = notificationCenter
        startObserving()
        refresh()
    }

    deinit {
        tokens.forEach(notificationCenter.removeObserver)
    }

    /// 볼륨 목록이 바뀔 때마다 메인 스레드에서 불린다. 반환값을 들고 있는 동안만 불린다.
    /// 등록 시점의 목록은 `volumes`로 읽는다.
    func observe(_ handler: @escaping ([VolumeInfo]) -> Void) -> Observation {
        observers.add(handler)
    }

    /// 목록을 다시 읽는다. 알림이 겹치면 마지막 결과만 반영한다.
    func refresh() {
        generation += 1
        let current = generation
        let lister = lister
        queue.async { [weak self] in
            let volumes = lister.volumes()
            DispatchQueue.main.async {
                self?.apply(volumes, generation: current)
            }
        }
    }

    private func apply(_ newVolumes: [VolumeInfo], generation current: Int) {
        guard current == generation, newVolumes != volumes else { return }
        volumes = newVolumes
        observers.notify(newVolumes)
    }

    private func startObserving() {
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ]
        for name in names {
            let token = notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            }
            tokens.append(token)
        }
    }
}
