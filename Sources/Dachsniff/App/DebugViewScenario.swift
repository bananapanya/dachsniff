import AppKit
import DachsniffCore

/// 5단계(보기) 스냅샷 시나리오 `views`, `views-files`, `views-live`를 돌린다.
///
/// - 임시 폴더 트리(`DebugSnapshotFixture`: 여러 단계 폴더, 직접 그린 그림, 한글 이름, 숨김 폴더)에 숨김 파일과
///   종류가 다른 파일 몇 개를 더해 쓴다. 파일은 그 트리 안에서만 바꾸고, 종료할 때 트리와 이 시나리오가 휴지통에 보낸 항목을 지운다.
/// - 명령은 메뉴와 같은 메서드로 부른다. 확인할 내용은 표준 오류에 적고(경로는 트리 기준 상대 경로), 중간 상태는 `-이름.png`로 찍는다.
/// - 폴더별 보기 기억은 스냅샷 모드의 임시 `view-settings.json`에 쓴다(사용자 설정을 건드리지 않는다).
final class DebugViewScenario {
    typealias Step = (title: String, action: (@escaping () -> Void) -> Void)

    /// 이 프로세스만의 임시 트리. 처음 쓸 때 만든다.
    static let fixture: DebugSnapshotFixture = {
        guard let fixture = try? DebugSnapshotFixture.make() else {
            DebugSnapshot.log("임시 트리를 만들 수 없습니다.")
            exit(1)
        }
        let extras = [".숨김 메모.txt": "숨김 파일\n", "사진/목록.txt": "바다, 산, 도시\n", "사진/설명.md": "# 사진\n"]
        for (path, text) in extras {
            try? text.write(to: fixture.root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        DebugSnapshot.atExit { fixture.remove() }
        return fixture
    }()

    static var root: URL { fixture.root }

    private static var current: DebugViewScenario?
    private static var trashedURLs: [URL] = []

    let controller: BrowserWindowController
    private var steps: [Step] = []
    private let done: () -> Void
    private var completionObservation: Observation?

    private init(controller: BrowserWindowController, done: @escaping () -> Void) {
        self.controller = controller
        self.done = done
    }

    static func run(_ scenario: DebugSnapshotScenario, on controller: BrowserWindowController, done: @escaping () -> Void) {
        let runner = DebugViewScenario(controller: controller, done: done)
        current = runner
        runner.start(scenario)
    }

    private func start(_ scenario: DebugSnapshotScenario) {
        completionObservation = controller.fileOperations.queue.observeCompletions { result in
            let names = result.resultURLs.map(\.lastPathComponent).joined(separator: ", ")
            DebugSnapshot.log("  작업 끝: \(result.operation.progressTitle) → \(result.outcome), 결과 [\(names)], 실패 \(result.failures.count)개")
            for case let .trashed(_, trashURL) in result.record.effects {
                Self.trashedURLs.append(trashURL)
            }
        }
        DebugSnapshot.atExit {
            for url in Self.trashedURLs where url.path.contains("/.Trash/") {
                try? FileManager.default.removeItem(at: url)
            }
        }
        switch scenario {
        case .viewsFiles: steps = fileSteps()
        case .viewsLive: steps = liveSteps()
        case .browserTools: steps = browserSteps()
        case .lightweight: steps = lightweightSteps()
        case .lean: steps = leanSteps()
        default: steps = viewSteps()
        }
        // 처음 목록을 읽을 시간을 준다.
        after(0.6) { self.next() }
    }

    private func next() {
        guard !steps.isEmpty else {
            DebugSnapshot.log("시나리오 끝")
            Self.current = nil
            done()
            return
        }
        let step = steps.removeFirst()
        DebugSnapshot.log("▶ \(step.title)")
        step.action { [weak self] in
            self?.after(0.3) { self?.next() }
        }
    }

    // MARK: - 기다리기

    func after(_ seconds: TimeInterval, _ body: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
    }

    /// 조건이 맞을 때까지(또는 `timeout`초까지) 기다린 뒤 `then`.
    func wait(_ title: String, timeout: TimeInterval = 6, until condition: @escaping () -> Bool, then: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        func poll() {
            if condition() { return then() }
            if Date() > deadline {
                DebugSnapshot.log("  기다리다 그만둠: \(title)")
                return then()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
        }
        poll()
    }

    /// 파일 작업 큐가 비고 목록이 다시 읽힐 때까지 기다린다.
    func waitForOperations(then: @escaping () -> Void) {
        wait("작업 끝", until: { self.controller.fileOperations.queue.snapshots.isEmpty }) {
            self.after(0.6, then)
        }
    }

    // MARK: - 조회와 조작

    var browser: BrowserViewController {
        guard let browser = controller.activeBrowser else { fatalError("활성 탐색 화면이 없습니다.") }
        return browser
    }

    /// 트리 기준 상대 경로("사진/바다.png"). 트리 자신은 "(트리)".
    static func relative(_ url: URL) -> String {
        let base = ItemListDiff.key(for: root)
        let path = ItemListDiff.key(for: url)
        guard path.hasPrefix(base) else { return path }
        let rest = path.dropFirst(base.count).drop { $0 == "/" }
        return rest.isEmpty ? "(트리)" : String(rest)
    }

    func folder(_ path: String) -> URL {
        path.isEmpty ? Self.root : Self.root.appendingPathComponent(path, isDirectory: true)
    }

    /// 지금 폴더(컬럼 보기면 가장 깊은 컬럼)에서 이름으로 고른다.
    func select(_ names: [String]) {
        let urls = names.map { browser.currentURL.appendingPathComponent($0) }
        let found = browser.activeView.select(urls)
        DebugSnapshot.log("  선택: \(names.joined(separator: ", "))\(found ? "" : " (찾지 못함)")")
    }

    /// 메뉴 항목을 만들어 검사(체크 표시·켜짐)를 하고 그 항목으로 액션을 부른다.
    @discardableResult
    func menu(_ action: Selector, tag: Int = 0, value: String? = nil, perform: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        item.tag = tag
        item.representedObject = value
        if perform {
            _ = browser.perform(action, with: item)
        }
        _ = browser.validateMenuItem(item)
        return item
    }

    /// 보기 방식을 바꾼다(⌘1 아이콘, ⌘2 목록, ⌘3 컬럼, ⌘4 갤러리).
    func switchMode(_ mode: ViewMode) {
        let tag = (BrowserToolbar.modeOrder.firstIndex(of: mode) ?? 0) + 1
        menu(#selector(BrowserViewController.selectViewMode(_:)), tag: tag)
    }

    func capture(_ name: String) {
        DebugSnapshot.capture(controller.window, name: name)
    }
}
