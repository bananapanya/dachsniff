import AppKit
import DachsniffCore

/// 6·7단계(시스템 연동, Finder 대체) 스냅샷 시나리오 `system-menus`, `system-app`을 돌린다.
///
/// - 임시 트리에 태그를 붙인 파일과 가짜 볼륨 폴더("USB")를 만든다. iCloud 상태는 실제 iCloud 없이 장식 단계에서 가짜로 넣는다
///   (`ItemDecorationController.cloudOverride`). 파일은 이 트리 안에서만 바꾸고 종료할 때 지운다.
/// - 부작용이 있는 일은 하지 않는다: 기본 파일 뷰어·로그인 항목·전역 단축키를 등록하지 않고, 꺼내기는 가로채
///   (`VolumeEjectCommand.interceptor`) 해제 알림만 흉내 내며, 서버에 연결하지 않고, 공유 서비스로 아무것도 보내지 않는다
///   (하위 메뉴의 항목만 읽는다). 정보 창·설정 창은 띄워 찍기만 하고 아무것도 바꾸지 않는다.
/// - 메뉴는 실제 메뉴와 같은 객체(`FileContextMenu`, 파일 메뉴의 `FileMenuController`)를 채운 뒤 검사해 제목과 켜짐을 적는다.
final class DebugSystemScenario {
    typealias Step = (title: String, action: (@escaping () -> Void) -> Void)

    /// 이 프로세스만의 임시 트리.
    static let root: URL = {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        let root = base.appendingPathComponent("dachsniff-stage67-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        do {
            try buildTree(at: root)
        } catch {
            DebugSnapshot.log("임시 트리를 만들 수 없습니다: \(error.localizedDescription)")
            exit(1)
        }
        DebugSnapshot.atExit { try? FileManager.default.removeItem(at: root) }
        return root
    }()

    /// 앱의 명령 연결(설정 창, 열기 요청, 다시 열기). `AppDelegate`가 시나리오를 시작하기 전에 넣는다.
    static weak var router: AppCommandRouter?

    /// 가짜 iCloud 상태(이름으로).
    static let cloudStates: [String: CloudSyncInfo] = [
        "클라우드.pdf": CloudSyncInfo(state: .notDownloaded),
        "받은 파일.txt": CloudSyncInfo(state: .current),
        "올리는 중.txt": CloudSyncInfo(state: .uploading(percent: 40)),
        "오류.txt": CloudSyncInfo(state: .error("네트워크 연결 없음"), isShared: true),
    ]

    /// 가짜 볼륨: 트리 안의 "USB" 폴더를 꺼낼 수 있는 외장 볼륨처럼 보이게 한다(사이드바·꺼내기 메뉴 확인용).
    static var fakeVolume: VolumeInfo {
        VolumeInfo(url: root.appendingPathComponent("USB", isDirectory: true), name: "USB",
                   isEjectable: true, isRemovable: true, isInternal: false)
    }

    private static var current: DebugSystemScenario?

    let controller: BrowserWindowController
    private var steps: [Step] = []
    private let done: () -> Void

    private init(controller: BrowserWindowController, done: @escaping () -> Void) {
        self.controller = controller
        self.done = done
    }

    static func run(_ scenario: DebugSnapshotScenario, on controller: BrowserWindowController, done: @escaping () -> Void) {
        ItemDecorationController.cloudOverride = { cloudStates[$0.lastPathComponent] }
        VolumeEjectCommand.interceptor = { DebugSnapshot.log("  꺼내기 요청(가로챔, 실제로 꺼내지 않음): \($0.name)") }
        let runner = DebugSystemScenario(controller: controller, done: done)
        current = runner
        runner.steps = scenario == .systemApp ? runner.appSteps() : runner.menuSteps()
        runner.after(0.8) { runner.next() }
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

    // MARK: - 트리

    /// 태그: 보고서(빨강 + 사용자 태그 "프로젝트"), 메모(초록·파랑·노랑·보라 → 점은 최근 3개), 폴더(주황), 일반(없음).
    private static func buildTree(at root: URL) throws {
        let manager = FileManager.default
        try? manager.removeItem(at: root)
        for folder in ["폴더", "USB/사진", "예제.app"] {
            try manager.createDirectory(at: root.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: true)
        }
        let files = ["보고서.txt", "메모.md", "일반.txt", "클라우드.pdf", "받은 파일.txt", "올리는 중.txt", "오류.txt", "보관.zip"]
        for name in files {
            try "\(name)\n".write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let service = TagService()
        try manager.createSymbolicLink(at: root.appendingPathComponent("바로가기"), withDestinationURL: root.appendingPathComponent("일반.txt"))
        try service.setTags([StandardTags.tag(for: .red)!], of: root.appendingPathComponent("보관.zip"))
        let project = FinderTag(name: "프로젝트", color: .blue)
        try service.setTags([StandardTags.tag(for: .red)!, project], of: root.appendingPathComponent("보고서.txt"))
        try service.setTags([.green, .blue, .yellow, .purple].compactMap(StandardTags.tag(for:)), of: root.appendingPathComponent("메모.md"))
        try service.setTags([StandardTags.tag(for: .orange)!], of: root.appendingPathComponent("폴더", isDirectory: true))
        TagCenter.shared.customTags.remember([project])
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

    // MARK: - 조회

    var browser: BrowserViewController {
        guard let browser = controller.activeBrowser else { fatalError("활성 탐색 화면이 없습니다.") }
        return browser
    }

    /// 트리 기준 상대 경로. 트리 자신은 "(트리)", 홈은 "~".
    static func relative(_ url: URL) -> String {
        let path = ItemListDiff.key(for: url)
        let base = ItemListDiff.key(for: root)
        if path == ItemListDiff.key(for: FileManager.default.homeDirectoryForCurrentUser) { return "~" }
        guard path.hasPrefix(base) else { return path }
        let rest = path.dropFirst(base.count).drop { $0 == "/" }
        return rest.isEmpty ? "(트리)" : String(rest)
    }

    func url(_ name: String) -> URL {
        Self.root.appendingPathComponent(name)
    }

    /// 지금 폴더에서 이름으로 고른다. 빈 배열이면 선택을 지운다.
    func select(_ names: [String]) {
        if names.isEmpty {
            browser.activeView.select([URL]())
            (browser.activeView as? FileListViewController)?.tableView.deselectAll(nil)
            (browser.activeView as? FileCollectionController)?.setSelection([], cursor: nil, scroll: false)
            DebugSnapshot.log("  선택: 없음")
            return
        }
        let found = browser.activeView.select(names.map { browser.currentURL.appendingPathComponent($0) })
        DebugSnapshot.log("  선택: \(names.joined(separator: ", "))\(found ? "" : " (찾지 못함)")")
    }

    func switchMode(_ mode: ViewMode) {
        let item = NSMenuItem(title: "", action: #selector(BrowserViewController.selectViewMode(_:)), keyEquivalent: "")
        item.tag = (BrowserToolbar.modeOrder.firstIndex(of: mode) ?? 0) + 1
        _ = browser.perform(#selector(BrowserViewController.selectViewMode(_:)), with: item)
    }

    /// 보기 방식을 바꾸고 새 화면이 항목을 읽을 때까지 기다린다.
    func switchMode(_ mode: ViewMode, then: @escaping () -> Void) {
        switchMode(mode)
        wait("\(mode.title) 보기 읽기", until: { self.browser.activeView.itemCount > 0 }) {
            self.after(0.3, then)
        }
    }

    func capture(_ name: String, window: NSWindow? = nil) {
        DebugSnapshot.capture(window ?? controller.window, name: name)
    }

    /// 칸의 탭들과 활성 탭의 선택.
    func logTabs(_ label: String = "탭") {
        for controller in (Self.router?.coordinator?.controllers ?? [self.controller]) {
            let panes = controller.layout.panes.map { pane in
                pane.tabs.enumerated().map { index, tab in
                    index == pane.selectedIndex ? "[\(Self.relative(tab.url))]" : Self.relative(tab.url)
                }.joined(separator: ", ")
            }
            let selection = controller.activeBrowser?.activeView.selectedItems.map(\.name).joined(separator: ", ") ?? ""
            DebugSnapshot.log("  \(label): \(panes.joined(separator: " | ")) · 선택 [\(selection)]")
        }
    }
}
