import AppKit
import DachsniffCore

/// 용량 변화 창(윈도우 > 용량 변화…). 앱에 하나만 둔다.
final class FolderSizeChangesWindowController: NSWindowController, NSWindowDelegate {
    /// 추이를 보여도 표가 열 줄쯤 보이는 크기.
    static let defaultSize = NSSize(width: 760, height: 600)

    let content = FolderSizeChangesViewController()
    private let model: FolderSizeChangesModel
    private static let size = WindowSizeMemory(key: "folderSizeChangesWindowSize")
    /// 한 번 띄운 뒤에는 사용자가 옮긴 자리를 지킨다.
    private var isPlaced = false

    init(model: FolderSizeChangesModel) {
        self.model = model
        super.init(window: Self.makeWindow(content))
        window?.delegate = self
        window.map(Self.size.restore)
        content.onRefresh = { [weak self] in self?.model.refresh() }
        content.onSelectDay = { [weak self] in self?.model.select($0) }
        content.onSetRecording = { [weak self] in self?.model.setRecording($0) }
        model.onChange = { [weak self] in self?.content.show($0) }
        content.show(model.content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    static func makeWindow(_ content: NSViewController) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = "용량 변화"
        window.isReleasedWhenClosed = false
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.surface
        window.contentViewController = content
        window.setContentSize(defaultSize)
        window.contentMinSize = NSSize(width: 620, height: 420)
        return window
    }

    func show() {
        if !isPlaced { window?.center() }
        isPlaced = true
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        model.refresh()
    }

    /// 다른 창에서 파일을 지우고 돌아왔을 때 새로 센다.
    func windowDidBecomeKey(_ notification: Notification) {
        model.refresh()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        window.map(Self.size.save)
    }

    func windowWillClose(_ notification: Notification) {
        window.map(Self.size.save)
        model.close()
    }
}
