import AppKit

/// 클릭과 끌기 판정은 항상 최종 배치를 따른다. 표시만 움직이고, 연속 입력은 화면에 보이는 위치에서 이어 간다.
enum ChromeMotion {
    private static let slideKey = "dachsniff.indicator"
    private static let fadeKey = "dachsniff.hover"

    static func isEnabled(in view: NSView) -> Bool {
        view.window?.isVisible == true && !view.isHiddenOrHasHiddenAncestor && !view.inLiveResize
            && DebugSnapshot.enablesMotion && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// 반복된 레이아웃 요청으로 같은 위치에 다시 놓더라도 진행 중인 이동은 끊지 않는다.
    static func place(_ indicator: NSView, at frame: NSRect, animated: Bool) {
        let old = indicator.frame
        guard old != frame else { return }
        let offset = old.minX - frame.minX + (indicator.layer?.presentation()?.transform.m41 ?? 0)
        indicator.frame = frame
        guard let layer = indicator.layer else { return }
        layer.removeAnimation(forKey: slideKey)
        guard animated, old.size == frame.size, old.width > 0, abs(offset) >= 0.5, isEnabled(in: indicator) else { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = offset
        animation.toValue = 0
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.75, 0.22, 1)
        animation.duration = abs(offset) > old.width * 1.5 ? 0.19 : 0.15
        layer.add(animation, forKey: slideKey)
    }

    static func stop(_ indicator: NSView) {
        indicator.layer?.removeAnimation(forKey: slideKey)
    }

    static func showHover(_ view: NSView, visible: Bool, animated: Bool) {
        let target: CGFloat = visible ? 1 : 0
        if !animated { view.layer?.removeAnimation(forKey: fadeKey) }
        guard view.alphaValue != target else { return }
        let start = CGFloat(view.layer?.presentation()?.opacity ?? Float(view.alphaValue))
        view.alphaValue = target
        guard animated, let layer = view.layer else { return }
        layer.removeAnimation(forKey: fadeKey)
        guard isEnabled(in: view), abs(start - target) > 0.01 else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = start
        animation.toValue = target
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        animation.duration = visible ? 0.09 : 0.13
        layer.add(animation, forKey: fadeKey)
    }
}

/// 단추의 기호나 클릭 영역은 바꾸지 않고 마우스가 올라간 자리만 밝히거나 어둡게 한다.
final class ChromeHoverView: NSView {
    var shape: (() -> NSBezierPath?)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        alphaValue = 0
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        Theme.hover.setFill()
        shape?()?.fill()
    }
}
