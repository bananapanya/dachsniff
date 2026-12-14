import AppKit
import DachsniffCore

/// 3단계(파일 작업) 스냅샷 시나리오를 돌린다.
///
/// - 파일은 시나리오가 만든 임시 폴더 안에서만 바꾼다. 종료할 때 그 폴더를 지운다.
///   휴지통으로 보낸 항목은 보통 실행 취소로 돌아오고, 남은 것(이 시나리오가 보낸 것만)은 종료할 때 지운다.
/// - 명령은 메뉴와 같은 메서드(`BrowserViewController`의 `@objc` 액션)로 부르고, 메뉴 켜짐·제목도 같은 검사로 확인한다.
/// - 단계마다 큐가 비고 목록을 다시 읽을 때까지 기다린 뒤 다음 단계로 간다. 확인할 내용은 표준 오류에 적는다.
final class DebugFileScenario {
    /// 이 프로세스만의 임시 폴더(링크를 푼 경로). 처음 쓸 때 원본 폴더와 대상 폴더를 만든다.
    static let root: URL = {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        let root = base.appendingPathComponent("DachsniffScenario-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        makeFixture(at: root)
        DebugSnapshot.atExit { try? FileManager.default.removeItem(at: root) }
        return root
    }()

    static var sourceFolder: URL { root.appendingPathComponent("원본", isDirectory: true) }
    static var targetFolder: URL { root.appendingPathComponent("대상", isDirectory: true) }

    /// 돌고 있는 시나리오. 끝날 때까지 살려 둔다.
    private static var current: DebugFileScenario?

    let controller: BrowserWindowController
    var operations: FileOperationCoordinator { controller.fileOperations }
    private var steps: [(title: String, action: () -> Void)] = []
    private let done: () -> Void
    private var completionObservation: Observation?
    /// 이 시나리오의 작업이 휴지통으로 보낸 항목(종료할 때 남아 있으면 지운다).
    private static var trashedURLs: [URL] = []

    private init(controller: BrowserWindowController, done: @escaping () -> Void) {
        self.controller = controller
        self.done = done
    }

    static func run(_ scenario: DebugSnapshotScenario, on controller: BrowserWindowController, done: @escaping () -> Void) {
        let runner = DebugFileScenario(controller: controller, done: done)
        current = runner
        runner.start(scenario)
    }

    private func start(_ scenario: DebugSnapshotScenario) {
        completionObservation = operations.queue.observeCompletions { [weak self] result in
            self?.record(result)
        }
        DebugSnapshot.atExit { Self.removeLeftoverTrash(Self.trashedURLs) }
        DebugSnapshot.log("임시 폴더: \(Self.root.path)")
        switch scenario {
        case .filesRename: steps = renameSteps()
        case .filesCut: steps = cutSteps()
        case .filesDrop:
            steps = dropSteps()
            DebugSnapshot.atExit { DebugDraggingInfo.releasePasteboard() }
        default: steps = sequenceSteps()
        }
        // 처음 목록을 읽을 시간을 준다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.next() }
    }

    // MARK: - 단계 진행

    private func next() {
        guard !steps.isEmpty else {
            DebugSnapshot.log("시나리오 끝")
            Self.current = nil
            done()
            return
        }
        let step = steps.removeFirst()
        DebugSnapshot.log("▶ \(step.title)")
        step.action()
        waitUntilIdle()
    }

    /// 큐가 비고, 끝난 작업 뒤의 목록 다시 읽기·시트 표시가 끝날 만큼 기다린다.
    private func waitUntilIdle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            if !self.operations.queue.hasUnfinishedOperations {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.next() }
            } else {
                self.waitUntilIdle()
            }
        }
    }

    private func record(_ result: FileOperationResult) {
        let names = result.resultURLs.map(\.lastPathComponent).joined(separator: ", ")
        DebugSnapshot.log("  작업 끝: \(result.operation.progressTitle) → \(result.outcome), 결과 [\(names)], 실패 \(result.failures.count)개")
        for case let .trashed(_, trashURL) in result.record.effects {
            Self.trashedURLs.append(trashURL)
        }
    }

    // MARK: - 화면 조회

    /// `index`번째 칸(0부터)의 선택된 탭의 탐색 화면.
    func browser(_ index: Int) -> BrowserViewController {
        let pane = controller.layout.panes[index]
        guard let browser = controller.paneArea.browser(forTab: pane.selectedTab.id) else {
            fatalError("칸 \(index)의 탐색 화면이 없습니다.")
        }
        return browser
    }

    /// 칸을 활성으로 만든다(사용자가 그 칸을 누른 것과 같다).
    func activate(_ index: Int) {
        controller.selectTab(controller.layout.panes[index].selectedTab.id)
    }

    func select(_ names: [String], in index: Int) {
        let browser = browser(index)
        let urls = names.map { browser.currentURL.appendingPathComponent($0) }
        browser.activeView.select(urls)
        DebugSnapshot.log("  선택(칸 \(index + 1)): \(names.joined(separator: ", "))")
    }

    /// 목록이 보여 주는 항목(선택은 *, 잘라낸 항목은 ~)과 디스크의 실제 항목을 적는다.
    func logListing(_ index: Int) {
        let browser = browser(index)
        let view = browser.activeView
        let selected = Set(view.selectedItems.map(\.url.path))
        let shown = view.items.map { item -> String in
            var name = item.name
            if selected.contains(item.url.path) { name = "*" + name }
            if browser.interactions.isCut(item.url) { name += "~" }
            return name
        }
        let disk = ((try? FileManager.default.contentsOfDirectory(atPath: browser.currentURL.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
        DebugSnapshot.log("  칸 \(index + 1) \(browser.currentURL.lastPathComponent) 목록: [\(shown.joined(separator: ", "))]")
        DebugSnapshot.log("  칸 \(index + 1) \(browser.currentURL.lastPathComponent) 디스크: [\(disk.joined(separator: ", "))]")
    }

    /// 메뉴 항목을 메뉴와 같은 검사에 넣어 제목과 켜짐을 적는다.
    func logMenu(_ action: Selector, title: String, in index: Int) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        let enabled = browser(index).validateMenuItem(item)
        DebugSnapshot.log("  메뉴 “\(item.title)”: \(enabled ? "켜짐" : "꺼짐")")
    }

    /// 창에 붙은 시트(알림)의 글자와 단추를 적고, `button`번째 단추(0부터)를 누른 것처럼 닫는다.
    func answerSheet(button: Int) {
        guard let window = controller.window, let sheet = window.attachedSheet else {
            DebugSnapshot.log("  시트 없음")
            return
        }
        DebugSnapshot.log("  시트: \(Self.texts(in: sheet.contentView).joined(separator: " | "))")
        let response = NSApplication.ModalResponse(NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + button)
        window.endSheet(sheet, returnCode: response)
    }

    private static func texts(in view: NSView?) -> [String] {
        guard let view else { return [] }
        var result: [String] = []
        if let button = view as? NSButton, !button.title.isEmpty {
            result.append("[\(button.title)]")
        } else if let field = view as? NSTextField, !field.stringValue.isEmpty {
            result.append(field.stringValue)
        }
        return result + view.subviews.flatMap { texts(in: $0) }
    }

    func after(_ seconds: TimeInterval, _ body: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
    }

    // MARK: - 준비와 정리

    private static func makeFixture(at root: URL) {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: root)
        let source = root.appendingPathComponent("원본", isDirectory: true)
        let files = ["a.txt", "b.txt", "c.txt", "보고서.txt", "폴더/안.txt"]
        for path in files {
            let url = source.appendingPathComponent(path)
            try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("\(path) 내용\n".utf8).write(to: url)
        }
        try? fileManager.createDirectory(at: root.appendingPathComponent("대상", isDirectory: true), withIntermediateDirectories: true)
    }

    /// 이 시나리오가 휴지통으로 보냈는데 아직 휴지통에 남은 항목만 지운다.
    private static func removeLeftoverTrash(_ urls: [URL]) {
        for url in urls where url.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
            DebugSnapshot.log("휴지통 정리: \(url.lastPathComponent)")
        }
    }
}

extension BrowserViewController {
    /// 스냅샷 시나리오용: 목록 보기 화면(표에 직접 끌어 놓기를 부를 때). 목록 보기가 아니면 멈춘다.
    var listView: FileListViewController {
        guard let list = activeView as? FileListViewController else { fatalError("목록 보기가 아닙니다.") }
        return list
    }
}
