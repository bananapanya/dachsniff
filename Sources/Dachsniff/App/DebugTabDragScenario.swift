import AppKit
import DachsniffCore

/// 탭 끌기 스냅샷 시나리오(`tab-drag`): 칸 내용 영역의 놓을 자리(분할·옮기기), 다른 창으로 옮기기, 새 창으로 떼어 내기,
/// 탭 문맥 메뉴를 차례로 한다.
///
/// - 마우스 없이 가짜 끌기 정보(`DebugDraggingInfo`)로 탭 막대·내용 영역의 놓기 검사·받기를 실제 끌기와 같은 메서드로 부른다.
/// - 떼어 내기는 끌기가 끝날 때와 같은 입구(`TabDragSession.begin`/`end`)를 부른다. 마우스 끌기 자체(시작, 금지 커서,
///   미끄러져 돌아가는 애니메이션, Esc 취소)는 여기서 확인할 수 없다.
/// - 단계마다 모든 창의 칸·탭·활성 칸과, 처음 만든 탐색 화면이 그대로인지(객체가 같은지, 이력)를 표준 오류에 적는다.
/// - 시스템 폴더를 읽기만 한다. 파일은 바꾸지 않는다.
final class DebugTabDragScenario {
    static let folders = ["/Applications", "/Library", "/System", "/usr", "/bin", "/sbin"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    }

    /// 칸 하나에 탭 6개(위 폴더들). 첫 탭이 선택돼 있다.
    static func workspace() -> WorkspaceState {
        var layout = PaneLayout(url: folders[0])
        for url in folders.dropFirst().reversed() {
            layout.addTab(url: url, selecting: false)
        }
        return WorkspaceState(windows: [WindowState(layout: layout)])
    }

    /// 돌고 있는 시나리오. 끝날 때까지 살려 둔다.
    private static var current: DebugTabDragScenario?

    let first: BrowserWindowController
    let coordinator: WorkspaceCoordinator
    /// 처음 보여 줄 때 만든 탐색 화면(탭 id별). 옮긴 뒤에도 같은 객체인지 비교한다.
    var originalBrowsers: [UUID: ObjectIdentifier] = [:]
    /// 폴더 이름 → 탭 id(처음 배치 기준).
    var tabs: [String: UUID] = [:]
    var steps: [(title: String, action: () -> Void)] = []
    private let done: () -> Void

    private init(first: BrowserWindowController, coordinator: WorkspaceCoordinator, done: @escaping () -> Void) {
        self.first = first
        self.coordinator = coordinator
        self.done = done
    }

    static func run(on controller: BrowserWindowController, done: @escaping () -> Void) {
        guard let coordinator = DebugSystemScenario.router?.coordinator else {
            DebugSnapshot.log("작업 공간 조율자 없음")
            done()
            return
        }
        let runner = DebugTabDragScenario(first: controller, coordinator: coordinator, done: done)
        current = runner
        DebugSnapshot.atExit { DebugDraggingInfo.releasePasteboard() }
        runner.steps = runner.allSteps()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { runner.next() }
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
        step.action()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.next() }
    }

    // MARK: - 찾기

    func tabID(_ name: String) -> UUID {
        tabs[name] ?? UUID()
    }

    func owner(ofTab tabID: UUID) -> BrowserWindowController? {
        coordinator.controller(containingTab: tabID)
    }

    /// 탭이 든 칸의 id.
    func pane(ofTab tabID: UUID) -> UUID? {
        owner(ofTab: tabID)?.layout.pane(containingTab: tabID)?.id
    }

    static func name(_ url: URL) -> String {
        url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
    }

    static func describe(_ operation: NSDragOperation) -> String {
        operation.isEmpty ? "받지 않음" : (operation.contains(.move) ? "이동" : "기타(\(operation.rawValue))")
    }
}
