import AppKit
import DachsniffCore

/// 퀵서치 창(Spotlight·Everything처럼 떠 있는 검색 패널). 앱에 하나만 두고 `toggle()`로 띄우고 닫는다.
///
/// 붙이는 쪽이 할 일: 메뉴 항목·전역 단축키를 `toggle()`에 잇고, `onReveal`에서 활성 칸에 상위 폴더를 열어
/// 항목을 선택한다. `onOpenFolder`를 주면 폴더에서 Return을 눌렀을 때 그 폴더를 연다(없으면 `onReveal`).
final class QuickSearchWindowController: NSWindowController, NSWindowDelegate {
    /// ⌘Return(및 `onOpenFolder`가 없을 때 폴더 열기). nil이면 Finder로 보여 준다.
    var onReveal: ((URL) -> Void)? {
        get { content.onReveal }
        set { content.onReveal = newValue }
    }

    /// 폴더에서 Return. nil이면 `onReveal`.
    var onOpenFolder: ((URL) -> Void)? {
        get { content.onOpenFolder }
        set { content.onOpenFolder = newValue }
    }

    let service: SearchIndexService
    private let content: QuickSearchViewController
    private let panel: QuickSearchPanel

    init(service: SearchIndexService) {
        self.service = service
        content = QuickSearchViewController(service: service)
        panel = QuickSearchPanel(contentRect: NSRect(x: 0, y: 0, width: 780, height: 470))
        super.init(window: panel)
        panel.contentViewController = content
        panel.setContentSize(NSSize(width: 780, height: 470))
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        panel.onKeyEquivalent = { [weak self] event in self?.content.handleKeyEquivalent(event) ?? false }
        content.onClose = { [weak self] in self?.close() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 외부 인터페이스

    /// 떠 있고 입력을 받는 중이면 닫고, 아니면 띄운다.
    func toggle() {
        if panel.isVisible, panel.isKeyWindow {
            close()
        } else {
            show()
        }
    }

    /// 지금 화면 가운데(조금 위)에 띄우고 검색 필드에 포커스를 준다. 지난 검색어가 선택된 채로 남는다.
    /// - Parameter activate: false면 앱을 앞으로 가져오지 않는다(스냅샷용).
    func show(activate: Bool = true) {
        service.start()
        if !panel.isVisible { centerOnActiveScreen() }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFront(nil)
        }
        content.prepareForShow()
    }

    /// 검색어를 넣고 띄운다.
    func show(query: String, activate: Bool = true) {
        show(activate: activate)
        content.setQuery(query)
    }

    override func close() {
        content.closeQuickLook()
        super.close()
    }

    func windowWillClose(_ notification: Notification) {
        content.prepareForClose()
    }

    /// 상태 줄에 보이는 문장(스냅샷 확인용).
    var statusSummary: String { content.statusBar.summary }

    /// 지금 표에 있는 결과(스냅샷 확인용).
    var resultHits: [SearchHit] { content.results.hits }

    // MARK: - 위치

    /// 마우스가 있는 화면의 가로 가운데, 세로는 가운데보다 조금 위(Spotlight 위치)에 둔다.
    private func centerOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = min(visible.maxY - size.height, visible.midY - size.height / 2 + visible.height * 0.1)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: max(visible.minY, y).rounded()))
    }
}
