import AppKit

/// 경로 바 배경. 빈 영역을 클릭하면 편집 모드로 들어가기 위한 클릭 전달을 맡는다.
final class PathBarBackgroundView: NSView {
    var onClick: (() -> Void)?

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = 5
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
