import AppKit

/// 반투명일 때는 창 뒤를 비추고, 사용자 테마의 색은 재질 위에 입힌다.
final class SidebarBackgroundView: NSView {
    private let effectView = NSVisualEffectView()
    private let tintView = SidebarTintView()
    private var observation: NotificationObservation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        effectView.material = .sidebar
        effectView.blendingMode = .behindWindow
        effectView.state = .followsWindowActiveState
        effectView.frame = bounds
        effectView.autoresizingMask = [.width, .height]
        addSubview(effectView)
        tintView.frame = bounds
        tintView.autoresizingMask = [.width, .height]
        addSubview(tintView)
        observation = NotificationObservation(name: ThemeManager.didChangeNotification, object: nil) { [weak self] in
            self?.applyTheme()
        }
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    private func applyTheme() {
        let theme = ThemeManager.shared
        let translucent = theme.usesTranslucentSidebar
        effectView.isHidden = !translucent
        tintView.isHidden = translucent && !theme.isCustom
        tintView.opacity = translucent ? 0.62 : 1
    }
}

private final class SidebarTintView: NSView {
    var opacity: CGFloat = 1 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.sidebar.withAlphaComponent(opacity).setFill()
        dirtyRect.fill(using: .sourceOver)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
