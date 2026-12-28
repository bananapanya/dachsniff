import AppKit

/// 정보 창들의 공통 틀: 고정 너비, 내용 높이에 맞춰 늘고 주는 창. 화면보다 길면 스크롤한다.
class InfoWindowBase: NSWindowController, NSWindowDelegate {
    private static let margin: CGFloat = 14
    static let contentWidth = InfoForm.width + 2 * (InfoSectionView.inset + margin)

    /// 창이 닫힌 뒤. 표시 관리자(`InfoWindowPresenter`)가 목록에서 지운다.
    var onClose: ((InfoWindowBase) -> Void)?

    let stack = NSStackView()
    private let scrollView = NSScrollView()

    init(title: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 400),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: true)
        window.title = title
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.surface
        super.init(window: window)
        window.delegate = self

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: Self.margin, bottom: 14, right: Self.margin)

        let document = TopAlignedDocumentView(content: stack)
        scrollView.documentView = document
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.backgroundColor = Theme.surface
        // 고정 너비 창이라 스크롤 막대가 자리를 차지해 창이 넓어지지 않게 한다.
        scrollView.scrollerStyle = .overlay
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.contentWidth),
        ])
        window.contentView = scrollView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    /// 구역들을 순서대로 놓는다. 구역 안 내용은 창 너비에 맞춘다.
    func install(_ views: [NSView]) {
        stack.setViews(views, in: .top)
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.margin).isActive = true
            if let tags = view as? NSTokenField {
                tags.bezelStyle = .roundedBezel
                tags.backgroundColor = Theme.field
            }
            (view as? InfoSectionView)?.onToggle = { [weak self] in self?.fitToContent() }
        }
    }

    /// 창 높이를 내용에 맞춘다. 위쪽 가장자리는 그대로 두고 아래로 늘고 준다.
    func fitToContent() {
        guard let window else { return }
        stack.layoutSubtreeIfNeeded()
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        let height = min(stack.fittingSize.height, visible * 0.9)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(width: Self.contentWidth, height: height)))
        guard abs(frame.height - window.frame.height) >= 1 || abs(frame.width - window.frame.width) >= 1 else { return }
        let top = window.frame.maxY
        frame.origin = NSPoint(x: window.frame.minX, y: top - frame.height)
        window.setFrame(frame, display: true, animate: false)
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }

    /// 하위 클래스가 덮어쓴다(델리게이트 메서드를 Objective-C에 보이게 여기서 선언한다).
    func windowDidBecomeKey(_ notification: Notification) {}
}

extension InfoWindowBase {
    /// 다른 정보 창에서 바뀐 것을 알리는 알림을 받는다. `object`가 자기 자신이면 무시한다.
    func observeChanges(for urls: @escaping () -> [URL], reload: @escaping () -> Void) -> [NSObjectProtocol] {
        let names = [TagCenter.didChangeNotification, InfoWindowPresenter.attributesDidChangeNotification]
        return names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, (note.object as AnyObject?) !== self else { return }
                let changed = note.userInfo?[InfoWindowPresenter.changedURLsKey] as? [URL] ?? []
                let mine = Set(urls().map(\.standardizedFileURL))
                if changed.contains(where: { mine.contains($0.standardizedFileURL) }) { reload() }
            }
        }
    }
}
