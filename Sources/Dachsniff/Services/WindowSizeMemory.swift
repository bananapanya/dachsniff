import AppKit

/// 보조 창의 크기를 기억했다가 다음에 열 때 되돌린다. 자리는 창마다 정하는 방법이 달라 다루지 않는다.
struct WindowSizeMemory {
    let key: String
    var defaults = AppStorage.defaults

    /// 저장한 크기가 있으면 맞춘다. 더 작은 화면에서 열어도 창이 화면을 벗어나지 않게 한다.
    func restore(_ window: NSWindow) {
        guard let text = defaults.string(forKey: key) else { return }
        let saved = NSSizeFromString(text), minimum = window.contentMinSize
        guard saved.width.isFinite, saved.height.isFinite, saved.width > 0, saved.height > 0 else { return }
        var size = saved
        if let screen = (window.screen ?? .main)?.visibleFrame {
            let largest = window.contentRect(forFrameRect: screen).size
            size = NSSize(width: min(size.width, largest.width), height: min(size.height, largest.height))
        }
        window.setContentSize(NSSize(width: max(size.width, minimum.width), height: max(size.height, minimum.height)))
    }

    /// 전체 화면의 크기는 사용자가 정한 것이 아니므로 남기지 않는다.
    func save(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        defaults.set(NSStringFromSize(window.contentRect(forFrameRect: window.frame).size), forKey: key)
    }
}
