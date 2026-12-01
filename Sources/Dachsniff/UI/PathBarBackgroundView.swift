import AppKit

/// 경로 바 배경. 빈 영역을 클릭하면 편집 모드로 들어가기 위한 클릭 전달을 맡는다.
final class PathBarBackgroundView: NSView {
    var onClick: (() -> Void)?

    override var wantsUpdateLayer: Bool { true }

    /// 테마가 바뀌면 `ThemeManager`가 다시 그리게 하고, 그때 색을 다시 넘긴다(레이어 색은 넘긴 때 값으로 굳는다).
    override func updateLayer() {
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = Theme.separator.cgColor
        layer?.backgroundColor = Theme.field.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
