import AppKit
import DachsniffCore

/// 보기 옵션 패널(⌘J). 떠 있는 작은 패널로, 한 칸의 `ViewSettings`를 고친다.
///
/// - 지금 보기 방식(`settings.mode`)에 맞는 조절기만 보여 준다.
/// - 사용자가 조절기를 바꾸면 `settings`를 고치고 `onChange`를 부른다. 바깥에서 `settings`를 넣으면
///   조절기만 맞추고 `onChange`는 부르지 않는다.
/// - 다른 칸이 활성이 되면 통합 쪽이 `show(for:settings:)`로 대상을 바꾼다(콜백도 그 칸 기준으로 다시 단다).
final class ViewOptionsPanelController: NSWindowController {
    var settings: ViewSettings {
        didSet { if !isReadingControls { syncControls() } }
    }
    var onChange: ((ViewSettings) -> Void)?
    /// "기본값으로 사용": 지금 설정을 모든 폴더의 기본값으로.
    var onUseAsDefaults: ((ViewSettings) -> Void)?
    /// "이 폴더 초기화": 이 폴더에 기억한 설정을 지운다. 통합 쪽이 새 설정을 `settings`로 넣어 준다.
    var onResetFolder: (() -> Void)?
    private(set) var folder: URL?

    private let controls = ViewOptionsControls()
    private var builtMode: ViewMode?
    private var isReadingControls = false

    init(settings: ViewSettings = .standard) {
        self.settings = settings
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 400),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        panel.titlebarAppearsTransparent = true
        panel.backgroundColor = Theme.surface
        panel.title = "보기 옵션"
        super.init(window: panel)
        controls.onUserChange = { [weak self] in
            self?.readControls()
        }
        controls.onUseAsDefaults = { [weak self] in
            guard let self else { return }
            self.onUseAsDefaults?(self.settings)
        }
        controls.onResetFolder = { [weak self] in
            self?.onResetFolder?()
        }
        syncControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 외부 인터페이스

    var isShown: Bool { window?.isVisible ?? false }

    /// 대상 폴더와 설정으로 바꾸고 패널을 앞에 띄운다. 이미 떠 있으면 내용만 바꾼다.
    func show(for folder: URL, settings: ViewSettings) {
        self.folder = folder
        window?.title = FolderDisplayCache.shared.name(for: folder)
        self.settings = settings
        if window?.isVisible != true {
            window?.center()
        }
        window?.orderFront(nil)
    }

    /// ⌘J: 떠 있으면 닫고, 아니면 띄운다.
    func toggle(for folder: URL, settings: ViewSettings) {
        if isShown {
            close()
        } else {
            show(for: folder, settings: settings)
        }
    }

    // MARK: - 조절기 동기화

    private func syncControls() {
        if builtMode != settings.mode {
            builtMode = settings.mode
            let content = controls.build(for: settings.mode)
            window?.contentView = content
            resize(to: content.fittingSize)
        }
        controls.update(from: settings)
    }

    /// 떠 있는 동안 크기가 바뀌면 위쪽 모서리를 고정한다(제목 막대가 움직이지 않게).
    private func resize(to size: NSSize) {
        guard let window else { return }
        let top = window.frame.maxY
        window.setContentSize(size)
        if window.isVisible {
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
        }
    }

    private func readControls() {
        var updated = settings
        controls.read(into: &updated)
        guard updated != settings else { return }
        isReadingControls = true
        settings = updated
        isReadingControls = false
        controls.update(from: settings)
        onChange?(settings)
    }
}
