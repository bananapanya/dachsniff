import AppKit
import DachsniffCore

/// 분할 트리의 칸 하나: 탭 막대와, 선택된 탭의 탐색 화면(`PaneContentDropView` 안).
///
/// 탐색 화면(`BrowserViewController`)은 탭 id로 `PaneAreaViewController`가 갖고 있다.
/// 탭을 다른 칸으로 옮겨도 이력·선택·스크롤 위치가 남게 하기 위해서다. 칸은 받은 화면을 보여 주기만 한다.
final class PaneViewController: NSViewController {
    let paneID: UUID
    let tabBar = TabBarView()
    /// 선택된 탭의 탐색 화면을 담고, 끌어 온 탭을 받는 곳(분할·옮기기).
    let contentView = PaneContentDropView()
    private weak var shownBrowser: BrowserViewController?

    init(paneID: UUID) {
        self.paneID = paneID
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override func loadView() {
        let root = PaneBackgroundView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        for view in [tabBar, contentView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: root.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: TabBarView.height),
            contentView.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
    }

    // MARK: - 외부 인터페이스

    /// 모델의 칸 상태를 반영한다. `browser`는 선택된 탭의 화면이다.
    func update(pane: Pane, browser: BrowserViewController, isActive: Bool) {
        tabBar.update(tabs: pane.tabs, selectedID: pane.selectedTab.id, isActivePane: isActive)
        show(browser)
    }

    /// 지금 보이는 탐색 화면.
    var browser: BrowserViewController? { shownBrowser }

    private func show(_ browser: BrowserViewController) {
        guard shownBrowser !== browser || browser.view.superview !== contentView else { return }
        if let shownBrowser, shownBrowser.view.superview === contentView {
            (shownBrowser.activeView as? FileListViewController)?.cancelSizeRequest()
            shownBrowser.view.removeFromSuperview()
        }
        let browserView = browser.view
        browserView.removeFromSuperview()
        browserView.translatesAutoresizingMaskIntoConstraints = true
        browserView.autoresizingMask = [.width, .height]
        browserView.frame = contentView.bounds
        contentView.addContent(browserView)
        shownBrowser = browser
        if browser.deferredFolderSizes { browser.refreshFolderSizes() }
    }
}

/// 칸의 바탕. 테마의 바탕색(`Theme.surface`)을 직접 칠해, 칸을 옮기거나 스냅샷으로 찍을 때도 같은 색으로 보이게 한다.
/// 위쪽 줄과 상태 줄은 이 바탕 위에 그린다.
private final class PaneBackgroundView: NSView {
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.surface.setFill()
        dirtyRect.fill()
    }
}
