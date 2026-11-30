import AppKit
import FinderPlusCore

/// 개발용: 창 없이 앱 바이너리 그대로 실제 디스크 색인을 재 본다(릴리스 빌드에서 App Nap·QoS까지 포함해 측정).
///
/// `FINDERPLUS_INDEX_BENCH=<임시 폴더>`로 실행한다.
/// - `/`를 읽기만 한다. 스냅샷은 그 폴더에만 쓰고, 설정은 비어 있는 별도 UserDefaults suite에서 읽기만 한다
///   (사용자의 Application Support·설정을 건드리지 않는다). 창·Dock 아이콘이 없다.
/// - 상태를 표준 출력에 찍는다. 준비되면 검색 몇 개를 재고 `stop()`에 걸린 시간을 찍은 뒤 종료한다.
/// - `FINDERPLUS_INDEX_BENCH_STOP_AFTER=<초>`: 그 시점에 `stop()`을 불러 걸린 시간을 찍고 종료한다.
/// - `FINDERPLUS_INDEX_BENCH_NO_ACTIVITY=1`: 색인 중 활동(App Nap 방지)을 잡지 않는다(비교용).
/// - `FINDERPLUS_INDEX_BENCH_LIMIT=<초>`: 이 시간 안에 준비되지 않으면 그대로 멈추고 종료한다(기본 600).
enum SearchIndexBenchmark {
    private static let environment = ProcessInfo.processInfo.environment

    static var directory: URL? {
        environment["FINDERPLUS_INDEX_BENCH"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// 요청됐으면 측정을 돌리고 끝나면 프로세스를 끝낸다. 아니면 바로 돌아온다.
    static func runIfRequested() {
        guard let directory else { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = BenchmarkDelegate(directory: directory, environment: environment)
        app.delegate = delegate
        app.run()
        exit(0)
    }
}

private final class BenchmarkDelegate: NSObject, NSApplicationDelegate {
    private let directory: URL
    private let stopAfter: TimeInterval?
    private let limit: TimeInterval
    private let holdsActivity: Bool
    private var service: SearchIndexService?
    private var observation: Observation?
    private let started = Date()
    private var lastLine = Date.distantPast
    private var finished = false

    init(directory: URL, environment: [String: String]) {
        self.directory = directory
        stopAfter = environment["FINDERPLUS_INDEX_BENCH_STOP_AFTER"].flatMap(TimeInterval.init)
        limit = environment["FINDERPLUS_INDEX_BENCH_LIMIT"].flatMap(TimeInterval.init) ?? 600
        holdsActivity = environment["FINDERPLUS_INDEX_BENCH_NO_ACTIVITY"] != "1"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "local.finderplus.FinderPlus.indexbench"
        let settings = SearchSettingsStore(defaults: UserDefaults(suiteName: suite) ?? .standard)
        let service = SearchIndexService(
            settings: settings, roots: ["/"], snapshotURL: directory.appendingPathComponent("index.snapshot")
        )
        service.holdsActivityWhileIndexing = holdsActivity
        self.service = service
        log("start (activity=\(holdsActivity))")
        observation = service.observeStatus { [weak self] status in self?.statusChanged(status) }
        service.start(after: 0)
        if let stopAfter {
            DispatchQueue.main.asyncAfter(deadline: .now() + stopAfter) { [weak self] in self?.finish("stop-after") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self] in self?.finish("limit") }
    }

    private func statusChanged(_ status: SearchIndexService.Status) {
        let ready = status.state == .ready
        if ready || Date().timeIntervalSince(lastLine) >= 5 {
            lastLine = Date()
            log("\(IndexStatusText.describe(status)) blocked=\(status.blockedPaths.count)")
        }
        if ready { finish("ready") }
    }

    private func finish(_ reason: String) {
        guard !finished, let service else { return }
        finished = true
        let status = service.status
        log("finish (\(reason)): state=\(status.state) entries=\(status.entryCount) build=\(status.lastBuildDuration.map { String(format: "%.1f s", $0) } ?? "-") snapshot=\(status.loadedFromSnapshot)")
        if status.state == .ready {
            for text in ["report", "e", "finder-plus"] {
                let begin = Date()
                let page = try? service.engine.search(SearchQuery(text: text))
                log(String(format: "search %@: %.1f ms (%d)", text, Date().timeIntervalSince(begin) * 1000, page?.totalCount ?? -1))
            }
        }
        let begin = Date()
        service.stop()
        log(String(format: "stop took %.0f ms", Date().timeIntervalSince(begin) * 1000))
        exit(0)
    }

    private func log(_ line: String) {
        print(String(format: "[%6.1fs] ", Date().timeIntervalSince(started)) + line)
        fflush(stdout)
    }
}
