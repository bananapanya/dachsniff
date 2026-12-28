import AppKit
import DachsniffCore

/// 화면 없이 UI를 확인하기 위한 개발용 스냅샷.
/// `DACHSNIFF_SNAPSHOT=/tmp/out.png`로 실행하면 창 내용을 PNG로 저장하고 종료한다.
///
/// - `DACHSNIFF_START_PATH`: 첫 탭의 폴더.
/// - `DACHSNIFF_SNAPSHOT_SCENARIO`: 창 배치(`DebugSnapshotScenario` 참고). 기본은 `single`.
/// - `DACHSNIFF_SNAPSHOT_APPEARANCE`: `light` 또는 `dark`. 없으면 시스템 설정을 따른다.
/// - `DACHSNIFF_SNAPSHOT_THEME`: 테마 id(`ThemeID`, 예: `dachs`, `frost`). 없거나 모르는 이름이면 기본 테마.
/// - `DACHSNIFF_SNAPSHOT_DELAY`: 찍기 전 대기 시간(초, 기본 1.5).
enum DebugSnapshot {
    private static let environment = ProcessInfo.processInfo.environment

    /// 스냅샷을 저장할 위치. nil이면 일반 실행.
    static var outputURL: URL? {
        environment["DACHSNIFF_SNAPSHOT"].map { URL(fileURLWithPath: $0) }
    }

    static var isActive: Bool { outputURL != nil }

    /// 시작 폴더 지정(스냅샷용).
    static var startURL: URL? {
        environment["DACHSNIFF_START_PATH"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// 찍을 창 배치. 알 수 없는 이름이면 `single`.
    static var scenario: DebugSnapshotScenario {
        environment["DACHSNIFF_SNAPSHOT_SCENARIO"].flatMap(DebugSnapshotScenario.init(rawValue:)) ?? .single
    }

    /// 지정한 외관. 앱 전체에 적용한다.
    private static var appearanceMode: AppearanceMode {
        environment["DACHSNIFF_SNAPSHOT_APPEARANCE"].flatMap(AppearanceMode.init(rawValue:)) ?? .system
    }

    /// 지정한 테마. 모르는 이름이면 nil(기본 테마).
    private static var theme: ThemeID? {
        environment["DACHSNIFF_SNAPSHOT_THEME"].flatMap(ThemeID.init(rawValue:))
    }

    private static var material: ThemeMaterial? {
        environment["DACHSNIFF_SNAPSHOT_MATERIAL"].flatMap(ThemeMaterial.init(rawValue:))
    }

    private static var glass: GlassAppearance {
        GlassAppearance(
            transparency: environment["DACHSNIFF_SNAPSHOT_TRANSPARENCY"].flatMap(Int.init) ?? GlassAppearance.standard.transparency,
            tint: environment["DACHSNIFF_SNAPSHOT_TINT"].flatMap(Int.init) ?? GlassAppearance.standard.tint)
    }

    /// 지정한 외관과 테마를 이 프로세스에만 적용한다.
    static func applyAppearance() {
        let manager = ThemeManager.shared
        manager.appearanceMode = appearanceMode
        if let theme { manager.themeID = theme }
        if let material { manager.material = material }
        manager.glass = glass
    }

    /// 보통은 중간 프레임이 찍히지 않게 한다. 연속 조작을 확인할 때만 실제 전환을 켠다.
    static let enablesMotion = !isActive || environment["DACHSNIFF_SNAPSHOT_MOTION"] == "1"

    private static var delay: TimeInterval {
        environment["DACHSNIFF_SNAPSHOT_DELAY"].flatMap(TimeInterval.init) ?? 1.5
    }

    /// 파일 작업이 쓸 클립보드. 스냅샷 모드에서는 사용자의 클립보드를 건드리지 않게 이 프로세스만의 것을 쓴다.
    static let pasteboard: NSPasteboard = {
        guard isActive else { return .general }
        let name = NSPasteboard.Name("local.dachsniff.snapshot.\(ProcessInfo.processInfo.processIdentifier)")
        let pasteboard = NSPasteboard(name: name)
        atExit { pasteboard.releaseGlobally() }
        return pasteboard
    }()

    private static var exitHandlers: [() -> Void] = []

    /// 찍고 종료하기 직전에 할 정리(시나리오가 만든 임시 폴더 지우기 등). 등록한 반대 순서로 한다.
    static func atExit(_ handler: @escaping () -> Void) {
        exitHandlers.append(handler)
    }

    /// 표준 오류에 한 줄 적는다(시나리오의 확인용 출력).
    static func log(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    /// 목록을 읽을 시간을 준 뒤 창을 찍고 종료한다. 확인용으로 창 제목과 배치를 표준 오류에 적는다.
    static func schedule(for controller: BrowserWindowController, to url: URL) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let window = controller.window else { exit(1) }
            FileHandle.standardError.write(Data(describe(controller).utf8))
            quit(write(window, to: url) ? 0 : 1)
        }
    }

    /// `atExit`로 등록한 정리를 하고 끝낸다.
    static func quit(_ code: Int32) -> Never {
        exitHandlers.reversed().forEach { $0() }
        exit(code)
    }

    private static func describe(_ controller: BrowserWindowController) -> String {
        let layout = controller.layout
        var lines = ["창 제목: \(controller.window?.title ?? "")"]
        for (index, pane) in layout.panes.enumerated() {
            let marker = pane.id == layout.activePaneID ? "*" : " "
            let tabs = pane.tabs.enumerated().map { offset, tab in
                (offset == pane.selectedIndex ? "[\(tab.url.path)]" : tab.url.path)
            }
            let size = controller.paneArea.paneFrameInWindow(pane.id).map { "\(Int($0.width))x\(Int($0.height))" } ?? "?"
            lines.append("\(marker)칸 \(index + 1) (\(size)): \(tabs.joined(separator: ", "))")
        }
        lines.append("분할 비율: \(fractionsDescription(layout.root))")
        lines.append("활성 탐색 화면: \(controller.activeBrowser?.currentURL.path ?? "없음")")
        lines.append("사이드바: \(controller.splitController.isSidebarVisible ? "보임" : "숨김"), 너비 \(Int(controller.splitController.sidebarWidth))")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func fractionsDescription(_ node: PaneNode) -> String {
        guard case .split(let split) = node else { return "-" }
        let own = split.fractions.map { String(format: "%.2f", $0) }.joined(separator: "/")
        let children = split.children.compactMap(\.split).map { fractionsDescription(.split($0)) }
        return ([own] + children).joined(separator: " ")
    }

    /// 중간 상태를 따로 찍는다. 출력 파일 이름 뒤에 `-이름`을 붙인 PNG(예: `out-results.png`)로 저장한다.
    static func capture(_ window: NSWindow?, name: String) {
        guard let window, let output = outputURL else { return }
        let base = output.deletingPathExtension().lastPathComponent
        let url = output.deletingLastPathComponent().appendingPathComponent("\(base)-\(name).png")
        log(write(window, to: url) ? "  찍음: \(url.path)" : "  찍지 못함: \(url.path)")
    }

    static func write(_ window: NSWindow, to url: URL) -> Bool {
        guard let view = window.contentView else { return false }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        // 창 바탕은 내용 뷰 밖에서 그려진다. 먼저 칠하지 않으면 반투명한 구분선과 글자가 흰 종이 위에 찍힌다.
        if let context = NSGraphicsContext(bitmapImageRep: bitmap) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                (window.isOpaque ? window.backgroundColor : .windowBackgroundColor).setFill()
                NSRect(origin: .zero, size: view.bounds.size).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        withoutScrollEdgeEffects(in: view) {
            view.cacheDisplay(in: view.bounds, to: bitmap)
        }
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }

    /// 스크롤 가장자리의 흐림 층을 숨기고 그린다. macOS 26부터 `NSScrollView`가 제목 줄 밑에 넣는 층인데,
    /// 화면 밖에서 그리면 흐리게 하는 대신 그 밑의 그림(사이드바 전체)을 지운다. 공개된 이름이 없어 클래스 이름으로 찾는다.
    private static func withoutScrollEdgeEffects(in view: NSView, _ body: () -> Void) {
        var hidden: [NSView] = []
        func hide(in view: NSView) {
            for subview in view.subviews where !subview.isHidden {
                if view is NSScrollView, subview.className.contains("ScrollPocket") {
                    subview.isHidden = true
                    hidden.append(subview)
                } else {
                    hide(in: subview)
                }
            }
        }
        hide(in: view)
        defer { hidden.forEach { $0.isHidden = false } }
        body()
    }
}
