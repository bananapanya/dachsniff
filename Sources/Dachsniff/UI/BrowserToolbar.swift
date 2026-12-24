import AppKit
import DachsniffCore

/// 탐색 화면 위쪽 줄: 뒤로·앞으로·위로, 경로 바, 보기 방식 단추(아이콘·목록·컬럼·갤러리), 미리보기, 공유, 터미널, 검색.
///
/// 단추의 액션은 `target`(탐색 화면)의 선택자로 보낸다. 보기 방식 단추는 `onModeChange`로 알린다.
/// 배치와 좁은 칸에서 접기는 `BrowserToolbarView`가 한다.
final class BrowserToolbar: NSObject {
    /// 보기 방식의 순서(Finder와 같다: ⌘1 아이콘, ⌘2 목록, ⌘3 컬럼, ⌘4 갤러리).
    static let modeOrder: [ViewMode] = ViewModeSymbol.order

    var onModeChange: ((ViewMode) -> Void)?

    let view: BrowserToolbarView
    let backButton: ToolbarButton
    let forwardButton: ToolbarButton
    let upButton: ToolbarButton
    let modeSwitcher = ViewModeSwitcher()
    /// 좁은 칸에서 보기 방식 넷 대신 보이는 메뉴 단추.
    let modeMenuButton = ViewModeMenuButton()
    /// 오른쪽 미리보기(⇧⌘P)를 켜고 끈다. 접히는 단추 가운데 마지막까지 남는다.
    let previewButton: ToolbarButton
    /// 선택한 항목의 공유 선택기(AirDrop, 메시지 등). 선택이 없으면 꺼진다.
    let shareButton: ToolbarButton
    let terminalButton: ToolbarButton
    /// 칸 안 검색(⌘F) 막대를 열고 닫는다. 좁은 칸에서도 숨기지 않는다.
    let searchButton: ToolbarButton

    init(target: AnyObject, pathBar: NSView, back: Selector, forward: Selector, up: Selector,
         preview: Selector, terminal: Selector, share: Selector, search: Selector) {
        backButton = Self.button(symbol: "chevron.left", label: "뒤로", target: target, action: back)
        forwardButton = Self.button(symbol: "chevron.right", label: "앞으로", target: target, action: forward)
        upButton = Self.button(symbol: "arrow.up", label: "상위 폴더", target: target, action: up)
        previewButton = Self.button(symbol: "sidebar.right", label: "미리보기", target: target, action: preview)
        shareButton = Self.button(symbol: "square.and.arrow.up", label: "공유", target: target, action: share)
        shareButton.isEnabled = false
        terminalButton = Self.button(symbol: "terminal", label: "여기서 터미널 열기", target: target, action: terminal)
        searchButton = Self.button(symbol: "magnifyingglass", label: "찾기", target: target, action: search)
        searchButton.toolTip = "찾기 (⌘F)"
        view = BrowserToolbarView(
            leading: [backButton, forwardButton, upButton], pathBar: pathBar,
            modeSwitcher: modeSwitcher, modeMenuButton: modeMenuButton,
            collapsible: [terminalButton, shareButton, previewButton], pinned: [searchButton])
        super.init()
        setPreviewActive(false)
        modeSwitcher.onSelect = { [weak self] mode in self?.onModeChange?(mode) }
        modeMenuButton.onSelect = { [weak self] mode in
            self?.modeSwitcher.select(mode)
            self?.onModeChange?(mode)
        }
    }

    func showMode(_ mode: ViewMode) {
        modeSwitcher.select(mode)
        modeMenuButton.show(mode)
    }

    func setShareEnabled(_ enabled: Bool) {
        if shareButton.isEnabled != enabled { shareButton.isEnabled = enabled }
    }

    /// 미리보기를 켠 폴더에서는 단추를 강조색으로 그린다.
    func setPreviewActive(_ active: Bool) {
        previewButton.showsAccentBackground = active
        previewButton.toolTip = active ? "미리보기 가리기 (⇧⌘P)" : "미리보기 표시 (⇧⌘P)"
        previewButton.setAccessibilityValue(active ? "켜짐" : "꺼짐")
    }

    /// 검색 막대가 떠 있는 동안 검색 단추를 강조색으로 그린다.
    func setSearchActive(_ active: Bool) {
        searchButton.showsAccentBackground = active
        searchButton.setAccessibilityValue(active ? "열림" : nil)
    }

    func updateNavigation(canGoBack: Bool, canGoForward: Bool, canGoUp: Bool) {
        backButton.isEnabled = canGoBack
        forwardButton.isEnabled = canGoForward
        upButton.isEnabled = canGoUp
    }

    // MARK: - 내부

    private static func button(symbol: String, label: String, target: AnyObject, action: Selector) -> ToolbarButton {
        let button = ToolbarButton(symbol: symbol, label: label, pointSize: 13, weight: .medium,
                                   size: NSSize(width: 30, height: 26))
        button.shape = .grouped
        button.target = target
        button.action = action
        return button
    }
}
