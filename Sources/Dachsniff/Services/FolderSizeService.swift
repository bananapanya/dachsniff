import Foundation
import DachsniffCore

/// 퀵서치 색인으로 센 폴더 크기(`FolderSizeTable`)를 앱에 하나 두고, 색인이 바뀌면 백그라운드에서 다시 센다.
///
/// - 처음 색인이 끝난 뒤에만 센다(`currentIndex`가 nil이 아닐 때). 처음 색인하는 동안의 합은 모자라서 보여 주지 않는다.
/// - 몇 초마다 색인이 바뀌었는지 보고, 바뀌었으면 다시 센다(760만 항목에서 70ms 안팎, 메모리가 압축돼 있으면 수 초).
///   세기는 색인 잠금 밖에서 한다(`FileIndex.folderSizes`). 그래서 오래 걸려도 색인 갱신과 폴더 열기를 막지 않는다.
///   세기와 확인은 모두 작업 큐에서 한다. 메인 스레드는 색인 잠금을 잡지 않는다.
/// - 새 표가 생기면 메인 스레드에서 알린다(`observe`). 탐색 화면은 보이는 폴더의 크기를 다시 채운다.
///
/// `table`은 어느 스레드에서나 읽을 수 있다. 나머지는 메인 스레드에서 쓴다.
final class FolderSizeService {
    /// 색인이 바뀌었는지 보는 간격(초). 바뀐 내용이 크기에 반영되기까지의 최대 지연이기도 하다.
    static let checkInterval: TimeInterval = 5

    private let lock = NSLock()
    private var latest: FolderSizeTable?
    /// `latest`를 만든 색인. 재색인으로 엔진이 바뀌면 새 색인으로 다시 센다. 작업 큐에서만 쓴다.
    private var latestIndex: ObjectIdentifier?
    private let observers = ObserverList<Void>()
    private let queue = DispatchQueue(label: "Dachsniff.FolderSizeService", qos: .utility)
    private var timer: Timer?
    private let currentIndex: () -> FileIndex?

    /// - Parameter currentIndex: 지금 셀 색인. 준비되지 않았으면 nil. 메인 스레드에서 불린다.
    init(currentIndex: @escaping () -> FileIndex?) {
        self.currentIndex = currentIndex
    }

    deinit {
        timer?.invalidate()
    }

    /// 마지막으로 센 표. 아직 없으면 nil. 어느 스레드에서나 읽을 수 있다.
    var table: FolderSizeTable? {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    /// 새 표가 생기면 메인 스레드에서 불린다. 반환값을 들고 있는 동안만 불린다.
    func observe(_ handler: @escaping () -> Void) -> Observation {
        observers.add { handler() }
    }

    /// 확인을 시작한다(곧바로 한 번, 그 뒤 `checkInterval`마다).
    func start() {
        guard timer == nil else { return }
        checkSoon()
        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in self?.checkSoon() }
        timer.tolerance = Self.checkInterval / 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 색인이 바뀌었으면(또는 다른 색인으로 바뀌었으면) 작업 큐에서 다시 센다.
    func checkSoon() {
        guard let index = currentIndex() else { return }
        queue.async { [weak self] in
            // 작업 큐가 직렬이라 확인이 몰려도 한 번에 하나만 센다. 앞의 것이 센 뒤에는 건너뛴다.
            guard let self else { return }
            if let table = self.table, table.isCurrent, self.latestIndex == ObjectIdentifier(index) { return }
            let table = index.folderSizes()
            self.latestIndex = ObjectIdentifier(index)
            self.lock.lock()
            self.latest = table
            self.lock.unlock()
            DispatchQueue.main.async { [weak self] in self?.observers.notify(()) }
        }
    }
}
