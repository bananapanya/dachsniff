import AppKit
import DachsniffCore

/// 스냅샷 모드의 창 배치. `DACHSNIFF_SNAPSHOT_SCENARIO`로 고른다.
///
/// 저장된 작업 공간은 읽지 않고 여기서 만든 상태로 창을 띄운다(사용자 상태를 건드리지 않기 위해).
enum DebugSnapshotScenario: String {
    /// 칸 하나, 탭 하나(첫 실행과 같다).
    case single
    /// 왼쪽 칸(탭 3개)과, 위아래로 나뉜 오른쪽 칸 둘(탭 2개씩). 오른쪽 아래 칸이 활성이다.
    case threePanes = "three-panes"
    /// `single`로 띄운 뒤 메뉴 명령과 같은 경로로 탭·분할을 바꾼다. 다시 그리기(diff)를 확인한다.
    case commands
    /// `commands` 뒤에 칸 C의 마지막 탭을 닫아 칸을 없애고(위아래 분할이 접힌다) 크기를 균등하게 한다.
    case commandsClose = "commands-close"
    /// 사이드바를 접은 칸 하나로 띄운 뒤 오른쪽으로 분할한다(칸 하나 → 분할로 바뀌는 다시 그리기 확인).
    case sidebarHidden = "sidebar-hidden"
    /// 3단계: 임시 폴더에서 이름 변경(확장자 뺀 선택, 취소) 뒤 새 폴더를 만들어 이름 입력란이 열린 채로 찍는다.
    case filesRename = "files-rename"
    /// 3단계: 임시 폴더에서 두 항목을 오려 두고(⌘X) 흐리게 그려진 채로 찍는다.
    case filesCut = "files-cut"
    /// 3단계: 임시 폴더 두 칸 사이에서 복사·이동·복제·가상본·압축·휴지통·실행 취소/복귀·이름 변경·오류를
    /// 메뉴와 같은 명령으로 차례로 하고, 단계마다 목록과 디스크 내용을 적는다.
    case filesSequence = "files-sequence"
    /// 3단계: `files-sequence`와 같은 두 칸에서 가짜 끌기로 목록(빈 곳·폴더 행·자기 자신)·탭·사이드바(행 위·행 사이)에
    /// 놓는다. 놓기 검사·받기를 실제 끌기와 같은 메서드로 부른다.
    case filesDrop = "files-drop"
    /// 4단계: 임시 폴더(한국어 이름)에서 칸 안 검색(⌘F)과 퀵서치 창에서 열기를 차례로 한다. 색인은 그 임시 폴더만 한다.
    case search
    /// 5단계: 임시 트리(그림, 한글 이름, 숨김 파일)에서 네 보기 방식, 선택을 지키는 전환, 폴더별 보기 기억(기본값·초기화),
    /// 목록·아이콘의 그룹, 미리보기 패널, 컬럼 보기의 검색, 숨김 파일, 경로 자동완성을 차례로 한다.
    case views
    /// 5단계: 아이콘·컬럼 보기에서 복제·이름 변경·새 폴더·잘라내기·놓기·실행 취소를 한다.
    case viewsFiles = "views-files"
    /// 5단계: 앱 몰래 파일을 만들고·바꾸고·지워 실시간 갱신(목록·아이콘·컬럼)을 확인한다.
    case viewsLive = "views-live"
    case browserTools = "browser-tools"
    case lightweight
    case lean
    /// 6단계: 태그를 붙인 임시 트리에서 문맥·파일·이동 메뉴(다음으로 열기·공유·태그·iCloud·꺼내기), 장식(목록·아이콘·컬럼·갤러리),
    /// 정보 창, 태그 변경과 실시간 갱신, 서비스 메뉴, 사이드바 태그 묶음, 꺼내기(가로챔)를 확인한다.
    case systemMenus = "system-menus"
    /// 7단계: 설정 창(실제 연결, 읽기만), 열기 요청(폴더 열기·Finder에서 보기), 마지막 창 닫은 뒤 다시 열기.
    case systemApp = "system-app"
    /// 탭 끌기: 칸 내용 영역에 놓아 분할·옮기기, 다른 창으로 옮기기, 새 창으로 떼어 내기, 탭 문맥 메뉴(`DebugTabDragScenario`).
    case tabDrag = "tab-drag"

    /// 띄울 작업 공간. `start`는 첫 탭의 폴더다(파일 작업 시나리오는 무시하고 임시 폴더를 쓴다).
    func workspace(start: URL) -> WorkspaceState {
        switch self {
        case .filesRename, .filesCut:
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: DebugFileScenario.sourceFolder))])
        case .search:
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: DebugSearchScenario.root))])
        case .views, .viewsFiles, .viewsLive, .browserTools, .lightweight, .lean:
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: DebugViewScenario.root))])
        case .systemMenus, .systemApp:
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: DebugSystemScenario.root))])
        case .filesSequence, .filesDrop:
            var layout = PaneLayout(url: DebugFileScenario.sourceFolder)
            layout.splitPane(layout.activePaneID, axis: .sideBySide, url: DebugFileScenario.targetFolder)
            return WorkspaceState(windows: [WindowState(layout: layout)])
        case .single, .commands, .commandsClose:
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: start))])
        case .tabDrag:
            return DebugTabDragScenario.workspace()
        case .threePanes:
            return WorkspaceState(windows: [WindowState(layout: threePaneLayout(start: start), sidebarWidth: 230)])
        case .sidebarHidden:
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: start), isSidebarVisible: false)])
        }
    }

    /// 창을 띄운 뒤 할 일. 끝나면 `done`을 부른다(파일 작업 시나리오는 작업이 끝난 뒤).
    func perform(on controller: BrowserWindowController, done: @escaping () -> Void) {
        switch self {
        case .filesRename, .filesCut, .filesSequence, .filesDrop:
            DebugFileScenario.run(self, on: controller, done: done)
        case .search:
            DebugSearchScenario.run(on: controller, done: done)
        case .views, .viewsFiles, .viewsLive, .browserTools, .lightweight, .lean:
            DebugViewScenario.run(self, on: controller, done: done)
        case .systemMenus, .systemApp:
            DebugSystemScenario.run(self, on: controller, done: done)
        case .tabDrag:
            DebugTabDragScenario.run(on: controller, done: done)
        default:
            perform(on: controller)
            done()
        }
    }

    private func perform(on controller: BrowserWindowController) {
        if self == .sidebarHidden {
            controller.splitPaneRight(nil)
            return
        }
        guard self == .commands || self == .commandsClose else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser

        controller.newBrowserTab(nil)                       // 칸 A: 탭 2개
        controller.sidebar.onSelect?(home)                  // 사이드바 클릭 → 활성 탭 이동
        controller.splitPaneRight(nil)                      // 칸 B (활성)
        controller.splitPaneDown(nil)                       // 칸 B 아래에 칸 C (활성)
        controller.sidebar.onOpenInNewTab?(Self.folder("/Applications"))   // 칸 C: 탭 2개
        let movingTab = controller.layout.activeTab.id
        controller.focusPreviousPane(nil)                   // 칸 B 활성
        let paneB = controller.layout.activePaneID
        controller.paneArea.onDropTab?(movingTab, paneB, 0) // C의 탭을 B 맨 앞으로 끌어 놓기
        if let outer = controller.layout.root.split, let splitView = Self.splitView(outer.id, in: controller.paneArea.view) {
            // 구분선 끌기: 마우스로 끌 때와 같은 경로로 옮기고, 모델이 따라오는지 본다.
            splitView.moveDivider(0, to: (splitView.bounds.width * 0.35).rounded())
        }
        controller.selectBrowserTabByNumber(nil)            // tag 없음: 아무 일도 없어야 한다
        controller.showNextBrowserTab(nil)                  // B: 다음 탭
        guard self == .commandsClose else { return }

        controller.focusNextPane(nil)                       // 칸 C 활성
        controller.closeBrowserTab(nil)                     // C의 마지막 탭 → 칸 C 닫힘, B 활성
        controller.equalizePaneSizes(nil)
    }

    private func threePaneLayout(start: URL) -> PaneLayout {
        var layout = PaneLayout(url: start)
        let left = layout.activePaneID
        layout.addTab(url: Self.folder("/Applications"), selecting: false)
        layout.addTab(url: FileManager.default.homeDirectoryForCurrentUser, selecting: false)

        guard let right = layout.splitPane(left, axis: .sideBySide, url: Self.folder("/System"), activate: false) else {
            return layout
        }
        layout.addTab(url: Self.folder("/Library"), toPane: right)
        guard let bottom = layout.splitPane(right, axis: .stacked, url: Self.folder("/usr")) else { return layout }
        layout.addTab(url: Self.folder("/Users"), toPane: bottom, selecting: false)

        if let outer = layout.root.split {
            layout.setFractions([0.42, 0.58], forSplit: outer.id)
        }
        if let inner = layout.parentSplit(of: bottom) {
            layout.setFractions([0.6, 0.4], forSplit: inner.id)
        }
        return layout
    }

    private static func splitView(_ id: UUID, in view: NSView) -> PaneSplitView? {
        if let splitView = view as? PaneSplitView, splitView.splitID == id { return splitView }
        for subview in view.subviews {
            if let found = splitView(id, in: subview) { return found }
        }
        return nil
    }

    private static func folder(_ path: String) -> URL {
        URL(fileURLWithPath: path, isDirectory: true)
    }
}
