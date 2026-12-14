import Foundation
import DachsniffCore

/// 퀵서치 색인으로 센 폴더 크기(`FolderSizeTable`)를 앱에 하나 두고, 색인이 바뀌면 화면에 알린다.
///
/// - 처음 색인이 끝난 뒤에만 준다(`currentIndex`가 nil이 아닐 때). 처음 색인하는 동안의 합은 모자라서 보여 주지 않는다.
/// - 합은 색인이 바뀔 때마다 색인 안에서 바로 고쳐진다(`IndexStore.subtreeAllocated`). 여기서 다시 세지 않는다.
///   (예전에는 바뀔 때마다 색인 전체를 다시 셌는데, 760만 항목에서 메모리가 압축돼 있으면 한 번에 몇 초씩
///   CPU 한 코어를 썼다.)
/// - 몇 초마다 색인이 바뀌었는지 보고, 바뀌었으면 메인 스레드에서 알린다(`observe`). 탐색 화면은 보이는 폴더의
///   크기를 다시 채운다. 확인은 작업 큐에서 한다. 메인 스레드는 색인 잠금을 잡지 않는다.
///
/// `table`은 어느 스레드에서나 읽을 수 있다. 나머지는 메인 스레드에서 쓴다.
final class FolderSizeService {
    /// 색인이 바뀌었는지 보는 간격(초). 바뀐 크기가 보이는 목록에 반영되기까지의 최대 지연이기도 하다.
    static let checkInterval: TimeInterval = 5

    private let lock = NSLock()
    private var latest: FolderSizeTable?
    /// `latest`가 읽는 색인과 마지막으로 알린 때의 변경 횟수. 작업 큐에서만 쓴다.
    private var latestIndex: ObjectIdentifier?
    private var notifiedChangeCount: Int?
    private let observers = ObserverList<Set<String>?>()
    private let queue = DispatchQueue(label: "Dachsniff.FolderSizeService", qos: .utility)
    private var timer: Timer?
    private let currentIndex: () -> FileIndex?

    /// - Parameter currentIndex: 지금 쓸 색인. 준비되지 않았으면 nil. 메인 스레드에서 불린다.
    init(currentIndex: @escaping () -> FileIndex?) {
        self.currentIndex = currentIndex
    }

    deinit {
        timer?.invalidate()
    }

    /// 지금 색인의 표. 아직 없으면 nil. 어느 스레드에서나 읽을 수 있다.
    var table: FolderSizeTable? {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }

    /// 새 표가 생기거나 색인이 바뀌면 메인 스레드에서 불린다. 반환값을 들고 있는 동안만 불린다.
    func observe(_ handler: @escaping (Set<String>?) -> Void) -> Observation {
        observers.add(handler)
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

    /// 색인이 바뀌었으면(또는 다른 색인으로 바뀌었으면) 알린다.
    func checkSoon() {
        guard let index = currentIndex() else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let identity = ObjectIdentifier(index)
            // 읽기 잠금을 잠깐 잡는다(색인을 고치는 중이면 이 작업 큐에서 기다린다).
            let changeCount = index.changeCount
            // 옛 색인이 풀린 자리에 새 색인이 오면 식별자가 같을 수 있어 표가 살아 있는지도 본다.
            let sameIndex = self.latestIndex == identity && self.table?.isAlive == true
            if sameIndex, self.notifiedChangeCount == changeCount { return }
            if !sameIndex {
                self.latestIndex = identity
                self.lock.lock()
                self.latest = index.folderSizes()
                self.lock.unlock()
            }
            self.notifiedChangeCount = changeCount
            let paths = index.takeFolderSizeChanges()
            if sameIndex, paths?.isEmpty == true { return }
            DispatchQueue.main.async { [weak self] in self?.observers.notify(sameIndex ? paths : nil) }
        }
    }
}
