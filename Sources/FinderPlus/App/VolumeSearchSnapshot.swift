import AppKit
import FinderPlusCore

/// 볼륨 색인의 개발용 스냅샷. `FINDERPLUS_SNAPSHOT_SCENARIO=search-volume`일 때 쓴다.
///
/// - 실제 볼륨은 쓰지 않는다. 임시 폴더 하나를 기본 루트로, 그 밖의 임시 폴더들을 가짜 볼륨(USB, 네트워크 NAS,
///   Time Machine 백업, 시동 볼륨 자리 `/`)으로 `VolumeListSource`에 넣는다. 시동 볼륨 자리는 정책이 늘 빼므로 읽지 않는다.
/// - 퀵서치 창만 띄워 볼륨이 붙으면 결과에 나오는지, 상태 줄이 "USB 색인 중 · 항목 …" → 사라짐으로 바뀌는지, 네트워크 켜기,
///   제외 폴더(엔진 교체 뒤 다시 넣기), 꺼내기 전 놓기(해제 전까지 다시 넣지 않음), 해제·다시 연결을 차례로 하고 표준 오류에 적는다.
/// - 중간 상태를 `-scanning.png`, `-volume.png`, `-settings.png`(설정 창 검색 탭)로 찍고, 마지막(USB 해제 뒤) 창을 출력 PNG로 찍는다.
/// - 끝나면 색인을 멈추고 임시 폴더를 지운다. 사용자 설정은 스냅샷용 임시 UserDefaults만 쓴다.
final class VolumeSearchSnapshot {
    static let scenarioName = "search-volume"
    static let query = "여행"

    static var isRequested: Bool {
        DebugSnapshot.isActive && ProcessInfo.processInfo.environment["FINDERPLUS_SNAPSHOT_SCENARIO"] == scenarioName
    }

    private static var current: VolumeSearchSnapshot?

    let output: URL
    let base: URL
    let source = FakeVolumeSource()
    let service: SearchIndexService
    let quickSearch: QuickSearchWindowController
    var settingsWindow: SettingsWindowController?
    var steps: [(title: String, action: (@escaping () -> Void) -> Void)] = []

    let boot = VolumeInfo(url: URL(fileURLWithPath: "/"), name: "Macintosh HD", isBoot: true)
    let usb: VolumeInfo
    let nas: VolumeInfo
    let backup: VolumeInfo

    static func run(to output: URL) {
        NSApp.appearance = DebugSnapshot.appearance
        let runner = VolumeSearchSnapshot(output: output)
        current = runner
        runner.start()
    }

    private init(output: URL) {
        self.output = output
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderPlusVolumeSearch-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.removeItem(at: temp)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        // 엔진은 실제 경로(`/private/var/…`)로 적으므로 이름 표를 맞추려고 처음부터 실제 경로를 쓴다.
        let base = URL(fileURLWithPath: SearchIndexService.canonicalPath(temp), isDirectory: true)
        self.base = base
        Self.makeFixture(at: base)
        func folder(_ name: String) -> URL { base.appendingPathComponent(name, isDirectory: true) }
        usb = VolumeInfo(url: folder("USB"), name: "USB", isEjectable: true, isRemovable: true, isInternal: false)
        nas = VolumeInfo(url: folder("NAS"), name: "NAS", isEjectable: true, isInternal: false, isLocal: false)
        backup = VolumeInfo(url: folder("백업"), name: "백업", isEjectable: true, isInternal: false, isTimeMachineBackup: true)

        // 스냅샷 모드의 설정은 실행마다 비운 임시 UserDefaults다. 기본값(외장 켬, 네트워크 끔)에서 시작한다.
        let settings = SearchSettingsStore(defaults: AppStorage.defaults)
        service = SearchIndexService(settings: settings, roots: [folder("기본").path], volumes: source)
        quickSearch = QuickSearchWindowController(service: service)
    }

    private func start() {
        DebugSnapshot.log("임시 폴더: \(base.path)")
        steps = makeSteps()
        service.start(after: 0)
        quickSearch.show(query: Self.query, activate: false)
        next()
    }

    private func next() {
        guard !steps.isEmpty else { return finish() }
        let step = steps.removeFirst()
        DebugSnapshot.log("▶ \(step.title)")
        step.action { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.next() }
        }
    }

    private func finish() {
        DebugSnapshot.log("시나리오 끝")
        let written = quickSearch.window.map { DebugSnapshot.write($0, to: output) } ?? false
        DebugSnapshot.log(written ? "  찍음: \(output.path)" : "  찍지 못함: \(output.path)")
        service.stop()
        try? FileManager.default.removeItem(at: base)
        exit(written ? 0 : 1)
    }

    // MARK: - 도우미

    /// 조건이 맞을 때까지(또는 `timeout`초까지) `interval`초마다 본 뒤 `then`.
    func wait(_ title: String, timeout: TimeInterval = 15, interval: TimeInterval = 0.05,
              until condition: @escaping () -> Bool, then: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        func poll() {
            if condition() { return then() }
            if Date() > deadline {
                DebugSnapshot.log("  기다리다 그만둠: \(title)")
                return then()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: poll)
        }
        poll()
    }

    /// 검색어로 다시 찾고 결과가 조건을 맞출 때까지 기다린다.
    func search(until condition: @escaping ([SearchHit]) -> Bool, then: @escaping () -> Void) {
        quickSearch.show(query: Self.query, activate: false)
        wait("검색 결과", timeout: 5, until: { condition(self.quickSearch.resultHits) }, then: then)
    }

    func hits(under volume: VolumeInfo) -> [SearchHit] {
        quickSearch.resultHits.filter { $0.path.hasPrefix(volume.url.path + "/") }
    }

    /// 상태 줄, 엔진이 든 볼륨 루트(이름으로), 요청한 볼륨 루트, 결과(이름 | 위치)를 적는다.
    func logState(_ label: String) {
        let status = service.status
        let held = status.volumeRoots.map(service.volumeDisplayName(forPath:))
        let requested = service.requestedVolumeRoots.map(service.volumeDisplayName(forPath:))
        DebugSnapshot.log("  [\(label)] 상태 줄: \(quickSearch.statusSummary)")
        DebugSnapshot.log("  [\(label)] 색인한 볼륨: \(held), 요청: \(requested), 훑는 중 \(status.scanningVolumes.count)개, 항목 \(status.entryCount)개")
        let formatter = QuickSearchResultFormatter()
        let rows = quickSearch.resultHits.map { "\($0.name) | \(relative(formatter.location(of: $0)))" }
        DebugSnapshot.log("  [\(label)] 결과 \(rows.count)개: \(rows.joined(separator: ", "))")
    }

    /// 로그를 짧게: 임시 폴더 경로를 `…`로 줄인다.
    func relative(_ path: String) -> String {
        path.replacingOccurrences(of: base.path, with: "…")
    }

    // MARK: - 준비

    /// 기본 루트 "기본", 가짜 볼륨 "USB"(훑는 동안을 보려고 4,000개 파일), "NAS", "백업"(Time Machine).
    private static func makeFixture(at base: URL) {
        let fileManager = FileManager.default
        var files = [
            "기본/여행 계획.txt", "기본/메모.txt",
            "USB/여행/여행 사진 001.jpg", "USB/여행/여행 사진 002.jpg", "USB/여행 일정.pdf",
            "NAS/공유/여행 정산.numbers",
            "백업/Backups.backupdb/Mac/여행 계획.txt",
        ]
        for group in 0..<40 {
            for item in 0..<100 { files.append(String(format: "USB/묶음 %02d/파일 %04d.dat", group, item)) }
        }
        for path in files {
            let url = base.appendingPathComponent(path)
            try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fileManager.createFile(atPath: url.path, contents: Data(path.utf8))
        }
    }
}

/// 스냅샷 시나리오가 주는 가짜 볼륨 목록. 바꾸면 `VolumeMonitor`처럼 메인 스레드에서 알린다.
final class FakeVolumeSource: VolumeListSource {
    private let observers = ObserverList<[VolumeInfo]>()

    var volumes: [VolumeInfo] = [] {
        didSet { observers.notify(volumes) }
    }

    func observe(_ handler: @escaping ([VolumeInfo]) -> Void) -> Observation {
        observers.add(handler)
    }
}
