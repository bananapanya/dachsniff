import AppKit
import FinderPlusCore

/// 탐색 화면의 내용 영역: 지금 보기 방식의 화면(목록·아이콘·컬럼·갤러리)과 오른쪽의 미리보기 패널(⇧⌘P).
///
/// - 화면은 한 번에 하나만 살아 있다. 보기 방식을 바꾸면 새 화면을 만들고 옛 화면은 버린다
///   (어떤 항목을 보여 주고 무엇을 고를지는 탐색 화면이 정한다). 모든 화면은 칸의 `interactions`를 같이 쓴다.
/// - 미리보기 패널은 접을 수 있고 구분선을 끌어 너비를 바꾼다. 접으면 패널을 버린다(Quick Look 보기를 붙잡지 않게).
///   보이는 동안 선택을 따라간다(잠시 모아서).
final class BrowserContentController: NSViewController, NSSplitViewDelegate {
    private(set) var activeView: PaneContentView
    private(set) var mode: ViewMode
    let interactions: FileItemInteractions

    private let splitView = NSSplitView()
    private let modeContainer = NSView()
    private let previewContainer = NSView()
    private(set) var previewPane: PreviewPaneViewController?
    private var previewWidth = PreviewPaneViewController.preferredWidth
    private let previewDebouncer = Debouncer(delay: 0.08)
    private var previewTarget: (urls: [URL], folder: URL)?

    static let minPreviewWidth: CGFloat = 200
    static let maxPreviewWidth: CGFloat = 640

    init(interactions: FileItemInteractions) {
        self.interactions = interactions
        mode = .list
        activeView = FileListViewController(interactions: interactions)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var isPreviewVisible: Bool { !previewContainer.isHidden }

    // MARK: - 보기 방식

    /// `mode`의 새 화면을 만들어 옛 화면과 바꾼다. 항목은 비어 있다(채우는 것은 부르는 쪽).
    @discardableResult
    func install(_ mode: ViewMode, settings: ViewSettings) -> PaneContentView {
        let old = activeView
        if old.isViewLoaded { old.view.removeFromSuperview() }
        old.removeFromParent()
        let view = Self.makeView(mode, settings: settings, interactions: interactions)
        activeView = view
        self.mode = mode
        addChild(view)
        embed(view.view)
        return view
    }

    private static func makeView(_ mode: ViewMode, settings: ViewSettings, interactions: FileItemInteractions) -> PaneContentView {
        let view: PaneContentView
        switch mode {
        case .list: view = FileListViewController(settings: settings, interactions: interactions)
        case .icon: view = IconViewController(settings: settings, interactions: interactions)
        case .gallery: view = GalleryViewController(settings: settings, interactions: interactions)
        case .column: view = ColumnViewController(interactions: interactions)
        }
        view.apply(settings)
        return view
    }

    private func embed(_ child: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        modeContainer.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: modeContainer.topAnchor),
            child.bottomAnchor.constraint(equalTo: modeContainer.bottomAnchor),
            child.leadingAnchor.constraint(equalTo: modeContainer.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: modeContainer.trailingAnchor),
        ])
    }

    // MARK: - 미리보기 패널

    /// 미리보기 패널을 보이거나 접는다.
    func setPreviewVisible(_ visible: Bool) {
        guard visible != isPreviewVisible else { return }
        if visible {
            let pane = PreviewPaneViewController()
            addChild(pane)
            pane.view.frame = previewContainer.bounds
            pane.view.autoresizingMask = [.width, .height]
            previewContainer.addSubview(pane.view)
            previewPane = pane
            previewContainer.isHidden = false
            splitView.adjustSubviews()
            splitView.setPosition(splitView.bounds.width - previewWidth - splitView.dividerThickness, ofDividerAt: 0)
            refreshPreview()
        } else {
            previewDebouncer.cancel()
            previewPane?.view.removeFromSuperview()
            previewPane?.removeFromParent()
            previewPane = nil
            previewContainer.isHidden = true
            splitView.adjustSubviews()
        }
    }

    /// 선택이 바뀌었을 때. 패널이 보이면 잠시 모아서 반영한다. `urls`가 비었으면 `folder`를 보여 준다.
    func previewSelection(_ urls: [URL], folder: URL) {
        previewTarget = (urls, folder)
        guard isPreviewVisible else { return }
        previewDebouncer.schedule { [weak self] in self?.refreshPreview() }
    }

    private func refreshPreview() {
        guard let previewPane, let target = previewTarget else { return }
        if previewPane.shownURLs == (target.urls.isEmpty ? [target.folder] : target.urls) { return }
        previewPane.show(target.urls, folder: target.folder)
    }

    // MARK: - 뷰 구성

    override func loadView() {
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self
        splitView.addSubview(modeContainer)
        splitView.addSubview(previewContainer)
        previewContainer.isHidden = true
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 0)
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 1)
        view = splitView
        if activeView.parent == nil {
            addChild(activeView)
            embed(activeView.view)
        }
    }

    // MARK: - NSSplitViewDelegate

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        max(proposedMinimumPosition, splitView.bounds.width - Self.maxPreviewWidth)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        min(proposedMaximumPosition, splitView.bounds.width - Self.minPreviewWidth)
    }

    func splitView(_ splitView: NSSplitView, shouldHideDividerAt dividerIndex: Int) -> Bool {
        previewContainer.isHidden
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard isPreviewVisible, previewContainer.frame.width >= Self.minPreviewWidth else { return }
        previewWidth = previewContainer.frame.width
    }
}
