import Foundation
import UniformTypeIdentifiers
import DachsniffCore

/// 폴더 크기를 하루에 한 번 기록하고, 지난 기록과 지금을 견준다(용량 변화 창).
///
/// 기록은 사용자가 켰을 때만 한다(처음에는 꺼져 있다). 꺼져 있으면 타이머도 색인도 쓰지 않는다. 켜져 있으면 앱을 켜고 조금 뒤와
/// 그 뒤 한 시간마다 오늘 기록이 있는지 보고, 없을 때만 색인을 잠깐 켜서 기록한다. 실패하면 다음 확인 때 다시 한다.
///
/// 메인 스레드에서 쓴다. 파일은 작업 큐에서 읽고 쓰며 결과는 메인 스레드에서 준다.
final class FolderSizeHistoryService {
    typealias Entry = FolderSizeHistoryStore.Entry

    static let enabledKey = "folderSizeHistoryEnabled"
    static var directory: URL { AppStorage.directory.appendingPathComponent("FolderSizes", isDirectory: true) }

    let index: SearchIndexService
    private let store: FolderSizeHistoryStore
    private let defaults: UserDefaults
    private let now: () -> Date
    private let launchDelay: TimeInterval
    private let checkInterval: TimeInterval
    private let queue = DispatchQueue(label: "Dachsniff.FolderSizeHistory", qos: .userInitiated)
    private let observers = ObserverList<Void>()
    private var timer: Timer?
    /// 오늘 기록을 만드는 동안 색인을 켜 둔다.
    private var reader: FolderSizeReader?
    /// 오늘 기록을 저장하지 못한 이유.
    private(set) var saveError: String?

    /// - Parameters:
    ///   - launchDelay: 앱을 켠 뒤 첫 확인까지(초). 켤 때의 바쁜 일을 피한다.
    ///   - checkInterval: 그 뒤의 확인 간격(초).
    init(
        index: SearchIndexService,
        store: FolderSizeHistoryStore = FolderSizeHistoryStore(directory: directory),
        defaults: UserDefaults = AppStorage.defaults,
        now: @escaping () -> Date = Date.init,
        launchDelay: TimeInterval = 5 * 60, checkInterval: TimeInterval = 3600
    ) {
        self.index = index
        self.store = store
        self.defaults = defaults
        self.now = now
        self.launchDelay = launchDelay
        self.checkInterval = checkInterval
    }

    deinit {
        timer?.invalidate()
    }

    /// 기록을 켜거나 끌 때, 오늘 기록이 끝나거나 실패했을 때 불린다.
    func observe(_ handler: @escaping () -> Void) -> Observation {
        observers.add(handler)
    }

    // MARK: - 기록

    /// 하루에 한 번 기록할지. 켜면 오늘 것을 바로 기록하고, 꺼도 지난 기록은 남는다.
    var isEnabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set {
            guard newValue != isEnabled else { return }
            defaults.set(newValue, forKey: Self.enabledKey)
            timer?.invalidate()
            timer = nil
            reader = nil
            saveError = nil
            if newValue {
                schedule(after: checkInterval)
                recordIfNeeded()
            }
            observers.notify(())
        }
    }

    /// 앱이 켜질 때 부른다. 기록이 꺼져 있으면 아무 일도 하지 않는다.
    func start() {
        if isEnabled { schedule(after: launchDelay) }
    }

    private func schedule(after delay: TimeInterval) {
        let timer = Timer(fire: Date(timeIntervalSinceNow: delay), interval: checkInterval, repeats: true) { [weak self] _ in
            self?.recordIfNeeded()
        }
        timer.tolerance = checkInterval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 기록이 켜져 있고 오늘 기록이 없으면 만든다.
    func recordIfNeeded() {
        guard isEnabled, reader == nil else { return }
        let date = now(), coverage = index.engine.configuration.coverage
        queue.async { [weak self, store] in
            guard !store.hasSample(on: date, coverage: coverage) else { return }
            DispatchQueue.main.async { self?.record() }
        }
    }

    private func record() {
        guard isEnabled, reader == nil else { return }
        let reader = FolderSizeReader(index: index)
        self.reader = reader
        reader.read { [weak self] in self?.save($0) }
    }

    private func save(_ sample: FolderSizeSample) {
        var sample = sample
        sample.date = now()
        queue.async { [weak self, store, sample] in
            var failure: String?
            do {
                try store.save(sample)
                store.prune(now: sample.date)
            } catch {
                failure = error.localizedDescription
                NSLog("Dachsniff: 폴더 크기를 기록하지 못했습니다. %@", error.localizedDescription)
            }
            DispatchQueue.main.async {
                self?.reader = nil
                self?.saveError = failure
                self?.observers.notify(())
            }
        }
    }

    // MARK: - 견주기

    var today: CalendarDay { store.day(of: now()) }

    /// 기록이 있는 날(오래된 날부터).
    func loadEntries(completion: @escaping ([Entry]) -> Void) {
        let date = now()
        queue.async { [store] in
            let entries = store.entries(now: date)
            DispatchQueue.main.async { completion(entries) }
        }
    }

    /// `entry`의 기록에서 `current`까지 무엇이 변했는지. 기록이 깨졌거나 센 범위가 다르면 nil.
    func compare(_ entry: Entry, with current: FolderSizeSample, completion: @escaping (FolderSizeChangeReport?) -> Void) {
        queue.async { [store] in
            let home = SearchIndexService.canonicalPath(FileManager.default.homeDirectoryForCurrentUser)
            let report = store.sample(for: entry).flatMap {
                FolderSizeChangeReport.compute(from: $0, to: current, home: home, isPackage: Self.isPackage)
            }
            DispatchQueue.main.async { completion(report) }
        }
    }

    /// `subjects`의 기록이 시작된 때부터 `current`까지의 추이. 기록을 모두 읽으므로 몇 초 걸릴 수 있다.
    /// 돌려준 것을 버리면 멈추고 `completion`을 부르지 않는다. 같은 작업 큐를 쓰므로, 새로 견주기 전에 버려야 표가 늦어지지 않는다.
    func loadTrends(
        of subjects: [FolderSizeTrend.Subject], to current: FolderSizeSample,
        completion: @escaping ([FolderSizeTrend.Subject: FolderSizeTrend]) -> Void
    ) -> Observation {
        let cancellation = SearchCancellation()
        queue.async { [store] in
            guard let trends = store.trends(of: subjects, to: current, isCancelled: { cancellation.isCancelled }) else { return }
            DispatchQueue.main.async {
                if !cancellation.isCancelled { completion(trends) }
            }
        }
        return Observation { cancellation.cancel() }
    }

    /// 지워진 폴더도 있으므로 디스크 대신 확장자로 가린다.
    private static func isPackage(_ path: String) -> Bool {
        let name = (path as NSString).pathExtension
        return !name.isEmpty && UTType(filenameExtension: name, conformingTo: .directory)?.conforms(to: .package) == true
    }
}
