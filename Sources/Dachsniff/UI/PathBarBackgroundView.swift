import AppKit

/// 빈 영역을 누르면 경로 편집을 시작한다. 편집 중에만 입력란 전체에 포커스를 표시한다.
final class PathBarBackgroundView: NSView {
    var onClick: (() -> Void)?
    var isEditing = false {
        didSet { needsDisplay = true }
    }

    private let surface = ChromeSurface(style: .field)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        surface.frame = bounds
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = surface.cornerRadius
        layer?.borderWidth = isEditing ? 2 : 0
        layer?.borderColor = isEditing ? Theme.indicator.cgColor : nil
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
