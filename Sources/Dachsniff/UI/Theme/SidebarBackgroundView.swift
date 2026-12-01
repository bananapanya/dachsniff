import AppKit

/// 사이드바 바탕. 기본 테마는 시스템 반투명 바탕(`NSVisualEffectView`), 다른 테마는 테마의 사이드바 색을 칠한다.
/// 테마가 바뀌면 둘을 바꾼다.
final class SidebarBackgroundView: NSView {
    private let effectView = NSVisualEffectView()
    private var observation: NotificationObservation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        effectView.material = .sidebar
        effectView.blendingMode = .behindWindow
        effectView.state = .followsWindowActiveState
        effectView.frame = bounds
        effectView.autoresizingMask = [.width, .height]
        addSubview(effectView)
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
        effectView.isHidden = ThemeManager.shared.isCustom
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard ThemeManager.shared.isCustom else { return }
        Theme.sidebar.setFill()
        dirtyRect.fill()
    }
}
