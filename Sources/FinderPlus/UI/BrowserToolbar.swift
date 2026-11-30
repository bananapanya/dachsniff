import AppKit
import FinderPlusCore

/// 탐색 화면 위쪽 줄: 뒤로·앞으로·위로, 경로 바, 보기 방식 단추(아이콘·목록·컬럼·갤러리), 공유, 터미널.
///
/// 단추의 액션은 `target`(탐색 화면)의 선택자로 보낸다. 보기 방식 단추는 `onModeChange`로 알린다.
final class BrowserToolbar: NSObject {
    /// 보기 방식의 순서(Finder와 같다: ⌘1 아이콘, ⌘2 목록, ⌘3 컬럼, ⌘4 갤러리).
    static let modeOrder: [ViewMode] = [.icon, .list, .column, .gallery]

    var onModeChange: ((ViewMode) -> Void)?

    let view: NSStackView
    let backButton: NSButton
    let forwardButton: NSButton
    let upButton: NSButton
    let modeControl: NSSegmentedControl
    /// 선택한 항목의 공유 선택기(AirDrop, 메시지 등). 선택이 없으면 꺼진다.
    let shareButton: NSButton

    init(target: AnyObject, pathBar: NSView, back: Selector, forward: Selector, up: Selector, terminal: Selector, share: Selector) {
        backButton = Self.button(symbol: "chevron.left", tooltip: "뒤로", target: target, action: back)
        forwardButton = Self.button(symbol: "chevron.right", tooltip: "앞으로", target: target, action: forward)
        upButton = Self.button(symbol: "arrow.up", tooltip: "상위 폴더", target: target, action: up)
        shareButton = Self.button(symbol: "square.and.arrow.up", tooltip: "공유", target: target, action: share)
        shareButton.isEnabled = false
        let terminalButton = Self.button(symbol: "terminal", tooltip: "여기서 터미널 열기", target: target, action: terminal)
        modeControl = Self.makeModeControl()
        view = NSStackView(views: [backButton, forwardButton, upButton, pathBar, modeControl, shareButton, terminalButton])
        view.orientation = .horizontal
        view.spacing = 6
        view.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        view.setHuggingPriority(.defaultHigh, for: .vertical)
        // 좁은 칸에서는 경로 바가 먼저 줄어든다.
        view.setClippingResistancePriority(.defaultLow, for: .horizontal)
        pathBar.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        pathBar.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        super.init()
        modeControl.target = self
        modeControl.action = #selector(modeChanged(_:))
    }

    func showMode(_ mode: ViewMode) {
        modeControl.selectedSegment = Self.modeOrder.firstIndex(of: mode) ?? -1
    }

    func setShareEnabled(_ enabled: Bool) {
        if shareButton.isEnabled != enabled { shareButton.isEnabled = enabled }
    }

    func updateNavigation(canGoBack: Bool, canGoForward: Bool, canGoUp: Bool) {
        backButton.isEnabled = canGoBack
        forwardButton.isEnabled = canGoForward
        upButton.isEnabled = canGoUp
    }

    // MARK: - 내부

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        guard Self.modeOrder.indices.contains(sender.selectedSegment) else { return }
        onModeChange?(Self.modeOrder[sender.selectedSegment])
    }

    private static func makeModeControl() -> NSSegmentedControl {
        let symbols: [ViewMode: String] = [
            .icon: "square.grid.2x2", .list: "list.bullet", .column: "rectangle.split.3x1", .gallery: "rectangle.bottomthird.inset.filled",
        ]
        let images = modeOrder.map { mode in
            NSImage(systemSymbolName: symbols[mode] ?? "questionmark", accessibilityDescription: mode.title) ?? NSImage()
        }
        let control = NSSegmentedControl(images: images, trackingMode: .selectOne, target: nil, action: nil)
        control.segmentStyle = .texturedRounded
        for (index, mode) in modeOrder.enumerated() {
            control.setToolTip("\(mode.title) 보기 (⌘\(index + 1))", forSegment: index)
            control.setWidth(26, forSegment: index)
        }
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        return control
    }

    private static func button(symbol: String, tooltip: String, target: AnyObject, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage()
        let button = NSButton(image: image, target: target, action: action)
        button.bezelStyle = .texturedRounded
        button.toolTip = tooltip
        return button
    }
}
