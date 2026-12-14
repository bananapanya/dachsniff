import AppKit

/// 탭을 놓을 자리 표시(탭 사이의 강조색 막대). 보이는 동안 자리를 옮기면 짧게 미끄러진다.
///
/// 자리는 놓기 처리(`TabBarView+Drop`)가 `frame`으로 정한다. 숨겨져 있다가 나타날 때는 바로 그 자리에 놓는다.
final class TabDropIndicatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var frame: NSRect {
        get { super.frame }
        set {
            guard ChromeMotion.isEnabled(in: self), super.frame.width > 0,
                  newValue.size == super.frame.size, newValue != super.frame else {
                super.frame = newValue
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                context.allowsImplicitAnimation = true
                super.frame = newValue
            }
        }
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Theme.indicator.cgColor
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
