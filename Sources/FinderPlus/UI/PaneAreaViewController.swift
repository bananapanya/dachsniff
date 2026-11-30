import AppKit
import FinderPlusCore

/// 창 오른쪽의 칸 영역. `PaneLayout` 트리를 중첩된 분할 뷰로 그린다.
///
/// 모델을 따로 들고 있지 않는다. `render`로 받은 레이아웃과 지금 뷰를 id로 맞춰 보고,
/// 바뀐 곳만 고친다. 칸·분할·탭 id가 그대로면 같은 뷰와 컨트롤러를 다시 쓴다.
/// 사용자의 동작은 콜백으로 창에 알리고, 창이 모델을 바꾼 뒤 다시 `render`를 부른다.
final class PaneAreaViewController: NSViewController {
    var onSelectTab: ((UUID) -> Void)?
    var onCloseTab: ((UUID) -> Void)?
    /// 칸의 + 단추나 빈 곳 두 번 누르기.
    var onNewTab: ((_ paneID: UUID) -> Void)?
    var onDropTab: ((_ tabID: UUID, _ paneID: UUID, _ insertionIndex: Int) -> Void)?
    var onResizeSplit: ((_ splitID: UUID, _ fractions: [Double]) -> Void)?
    var canAcceptTab: ((UUID) -> Bool)?
    /// 탭에 파일을 놓았을 때: 놓은 파일, 탭 id, 복사·이동.
    var onDropFilesOnTab: ((_ urls: [URL], _ tabID: UUID, _ intent: TransferIntent) -> Void)?
    /// 탭을 처음 보여 줄 때 그 탭의 탐색 화면을 만든다. 콜백 연결은 창이 한다.
    var makeBrowser: ((PaneTab) -> BrowserViewController)?

    private var browsers: [UUID: BrowserViewController] = [:]
    private var paneControllers: [UUID: PaneViewController] = [:]
    private var splitViews: [UUID: PaneSplitView] = [:]
    private weak var rootView: NSView?

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    // MARK: - 조회

    /// 탭의 탐색 화면. 아직 한 번도 보이지 않은 탭이면 nil.
    func browser(forTab tabID: UUID) -> BrowserViewController? {
        browsers[tabID]
    }

    /// 창 좌표의 점이 들어 있는 칸.
    func paneID(atWindowPoint point: NSPoint) -> UUID? {
        paneControllers.first { _, controller in
            let view = controller.view
            return view.window != nil && view.bounds.contains(view.convert(point, from: nil))
        }?.key
    }

    /// 칸 뷰의 창 좌표 프레임. 스냅샷에서 비율이 화면에 반영됐는지 확인하는 데 쓴다.
    func paneFrameInWindow(_ paneID: UUID) -> NSRect? {
        paneControllers[paneID].map { $0.view.convert($0.view.bounds, to: nil) }
    }

    /// 뷰가 들어 있는 칸.
    func paneID(containing view: NSView) -> UUID? {
        paneControllers.first { _, controller in view.isDescendant(of: controller.view) }?.key
    }

    // MARK: - 그리기

    /// 레이아웃을 뷰에 반영한다. 사라진 칸·분할·탭의 뷰와 컨트롤러는 버린다.
    func render(_ layout: PaneLayout) {
        let tabIDs = Set(layout.panes.flatMap { $0.tabs.map(\.id) })
        let root = nodeView(layout.root, layout: layout)
        install(root)
        discardUnused(paneIDs: Set(layout.panes.map(\.id)), splitIDs: Self.splitIDs(in: layout.root), tabIDs: tabIDs)
    }

    private func nodeView(_ node: PaneNode, layout: PaneLayout) -> NSView {
        switch node {
        case .pane(let pane):
            let controller = paneController(for: pane.id)
            controller.update(pane: pane, browser: browser(for: pane.selectedTab), isActive: pane.id == layout.activePaneID)
            return controller.view
        case .split(let split):
            let splitView = self.splitView(for: split)
            splitView.setPaneViews(split.children.map { nodeView($0, layout: layout) })
            splitView.setFractions(split.fractions)
            return splitView
        }
    }

    /// 트리의 맨 위 뷰를 영역에 넣는다. 이전 맨 위 뷰는 이 영역에 바로 붙어 있을 때만 뗀다
    /// (칸 하나에서 분할로 바뀌면 이전 맨 위였던 칸 뷰는 이미 새 분할 안으로 옮겨져 있다).
    private func install(_ root: NSView) {
        if let old = rootView, old !== root, old.superview === view {
            old.removeFromSuperview()
        }
        if root.superview !== view {
            root.removeFromSuperview()
            root.translatesAutoresizingMaskIntoConstraints = true
            root.autoresizingMask = [.width, .height]
            root.frame = view.bounds
            view.addSubview(root)
        }
        rootView = root
    }

    private func discardUnused(paneIDs: Set<UUID>, splitIDs: Set<UUID>, tabIDs: Set<UUID>) {
        for (id, controller) in paneControllers where !paneIDs.contains(id) {
            controller.view.removeFromSuperview()
            controller.removeFromParent()
            paneControllers[id] = nil
        }
        for (id, splitView) in splitViews where !splitIDs.contains(id) {
            splitView.removeFromSuperview()
            splitViews[id] = nil
        }
        for (id, browser) in browsers where !tabIDs.contains(id) {
            browser.view.removeFromSuperview()
            browser.removeFromParent()
            browsers[id] = nil
        }
    }

    // MARK: - 만들기

    private func browser(for tab: PaneTab) -> BrowserViewController {
        if let existing = browsers[tab.id] { return existing }
        let browser = makeBrowser?(tab) ?? BrowserViewController(startURL: tab.url)
        browsers[tab.id] = browser
        addChild(browser)
        return browser
    }

    private func paneController(for paneID: UUID) -> PaneViewController {
        if let existing = paneControllers[paneID] { return existing }
        let controller = PaneViewController(paneID: paneID)
        let tabBar = controller.tabBar
        tabBar.onSelectTab = { [weak self] tabID in self?.onSelectTab?(tabID) }
        tabBar.onCloseTab = { [weak self] tabID in self?.onCloseTab?(tabID) }
        tabBar.onNewTab = { [weak self] in self?.onNewTab?(paneID) }
        tabBar.onDropTab = { [weak self] tabID, index in self?.onDropTab?(tabID, paneID, index) }
        tabBar.canAcceptTab = { [weak self] tabID in self?.canAcceptTab?(tabID) ?? false }
        tabBar.onDropFiles = { [weak self] urls, tabID, intent in self?.onDropFilesOnTab?(urls, tabID, intent) }
        paneControllers[paneID] = controller
        addChild(controller)
        return controller
    }

    private func splitView(for split: PaneSplit) -> PaneSplitView {
        if let existing = splitViews[split.id] { return existing }
        let splitView = PaneSplitView(splitID: split.id, axis: split.axis)
        splitView.onUserResize = { [weak self] fractions in
            self?.onResizeSplit?(split.id, fractions)
        }
        splitViews[split.id] = splitView
        return splitView
    }

    private static func splitIDs(in node: PaneNode) -> Set<UUID> {
        guard case .split(let split) = node else { return [] }
        return split.children.reduce(into: [split.id]) { $0.formUnion(splitIDs(in: $1)) }
    }
}
