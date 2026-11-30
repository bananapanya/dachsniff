import AppKit
import FinderPlusCore

/// 4단계(검색) 스냅샷 시나리오 `search`를 돌린다.
///
/// - 한국어 이름의 임시 폴더를 만들고 그 폴더만 색인한다(`AppDelegate`가 이 폴더를 루트로 색인을 만든다).
///   사용자의 디스크는 색인하지도 검색하지도 않는다. 범위는 늘 "현재 폴더"다.
/// - Spotlight는 임시 폴더를 색인하지 않을 수 있어 결과를 믿을 수 없다. 확인은 색인에서 온 결과로만 한다
///   (Spotlight가 같은 항목을 주면 경로로 합쳐진다).
/// - 명령은 메뉴와 같은 메서드로 부르고, 확인할 내용은 표준 오류에 적는다. 중간 상태는 `-이름.png`로 따로 찍는다.
/// - 종료할 때 임시 폴더와 이 시나리오가 휴지통에 보낸 항목을 지운다.
final class DebugSearchScenario {
    /// 이 프로세스만의 임시 폴더 안의 "검색" 폴더. 처음 쓸 때 만든다.
    /// `resolvingSymlinksInPath`가 `/private`를 떼므로 색인의 실제 경로(`/private/var/…`)와 다르다(경로 맞추기 확인).
    static let root: URL = {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("FinderPlusSearch-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        let root = base.appendingPathComponent("검색", isDirectory: true)
        makeFixture(at: root)
        DebugSnapshot.atExit { try? FileManager.default.removeItem(at: base) }
        return root
    }()

    /// 앱의 퀵서치 창(`AppDelegate`가 넣는다).
    static var quickSearch: QuickSearchWindowController?

    private static var current: DebugSearchScenario?
    private static var trashedURLs: [URL] = []

    let controller: BrowserWindowController
    var steps: [(title: String, action: (@escaping () -> Void) -> Void)] = []
    private let done: () -> Void
    private var completionObservation: Observation?

    private init(controller: BrowserWindowController, done: @escaping () -> Void) {
        self.controller = controller
        self.done = done
    }

    static func run(on controller: BrowserWindowController, done: @escaping () -> Void) {
        let runner = DebugSearchScenario(controller: controller, done: done)
        current = runner
        runner.start()
    }

    private func start() {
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
        DebugSnapshot.log("임시 폴더: \(Self.root.path)")
        steps = makeSteps()
        next()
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.next() }
        }
    }

    // MARK: - 조회

    var browser: BrowserViewController {
        guard let browser = controller.activeBrowser else { fatalError("활성 탐색 화면이 없습니다.") }
        return browser
    }

    var searchIndex: SearchIndexService? { controller.searchIndex }

    /// 조건이 맞을 때까지(또는 `timeout`초까지) 기다린 뒤 `then`.
    func wait(_ title: String, timeout: TimeInterval = 8, until condition: @escaping () -> Bool, then: @escaping () -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        func poll() {
            if condition() { return then() }
            if Date() > deadline {
                DebugSnapshot.log("  기다리다 그만둠: \(title)")
                return then()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: poll)
        }
        poll()
    }

    /// 파일 작업 큐가 빌 때까지 기다린다(결과가 검색 결과에 붙을 시간도 준다).
    func waitForOperations(then: @escaping () -> Void) {
        wait("작업 끝", until: { self.controller.fileOperations.queue.snapshots.isEmpty }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: then)
        }
    }

    /// 검색 막대에 조건을 넣는다. 막대가 입력을 모은 뒤 알리는 것과 같은 콜백을 부른다.
    func type(_ text: String, includesContent: Bool = false) {
        let bar = browser.search.bar
        bar.criteria = SearchBarView.Criteria(text: text, scope: .currentFolder, includesContent: includesContent)
        bar.onChange?(bar.criteria)
    }

    /// 색인에서 올 결과가 다 붙을 때까지 기다린다(Spotlight는 기다리되 결과는 믿지 않는다).
    func waitForResults(atLeast count: Int, then: @escaping () -> Void) {
        wait("검색 결과 \(count)개", until: { self.browser.search.results.count >= count && !self.browser.search.isSearching }, then: then)
    }

    /// 목록(선택은 *)과 상태 줄, 결과면 위치를 적는다.
    func logList(_ label: String = "목록") {
        let browser = self.browser
        let list = browser.activeView
        let selected = Set(list.selectedItems.map(\.url.path))
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let rows = list.items.map { item -> String in
            var row = (selected.contains(item.url.path) ? "*" : "") + item.name
            if browser.isShowingSearchResults {
                let parent = item.url.deletingLastPathComponent().standardized.path
                row += " @" + PaneSearchStatusText.location(ofParent: parent, basePaths: browser.search.scopePaths, home: home)
            }
            return row
        }
        DebugSnapshot.log("  \(label) (\(browser.currentURL.lastPathComponent), 결과 모드 \(browser.isShowingSearchResults ? "예" : "아니오")): [\(rows.joined(separator: ", "))]")
        DebugSnapshot.log("  상태 줄: \(browser.statusLabel.stringValue)")
    }

    /// 메뉴 항목을 메뉴와 같은 검사에 넣어 켜짐을 적는다.
    func logMenus(_ entries: [(String, Selector)]) {
        let states = entries.map { title, action -> String in
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            return "\(title) \(browser.validateMenuItem(item) ? "켜짐" : "꺼짐")"
        }
        DebugSnapshot.log("  메뉴: \(states.joined(separator: ", "))")
    }

    func select(_ names: [String]) {
        let urls = browser.activeView.items.filter { names.contains($0.name) }.map(\.url)
        browser.activeView.select(urls)
        DebugSnapshot.log("  선택: \(names.joined(separator: ", "))")
    }

    // MARK: - 준비

    private static func makeFixture(at root: URL) {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: root.deletingLastPathComponent())
        let files = [
            "보고서 2024.txt", "메모.txt", "사진/여행.jpg", "프로젝트/회의록.md", "프로젝트/주간 보고서.md",
            "프로젝트/자료/보고서 초안.txt", "프로젝트/자료/표.csv", "보관/옛 보고서/요약.txt", ".숨김 보고서.txt",
        ]
        for path in files {
            let url = root.appendingPathComponent(path)
            try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("\(path) 내용\n".utf8).write(to: url)
        }
    }
}
