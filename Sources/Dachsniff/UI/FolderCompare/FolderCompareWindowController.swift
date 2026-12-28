import AppKit
import DachsniffCore

/// 폴더 비교 창 하나. 여는 곳은 `WorkspaceCoordinator.compareFolders`다.
final class FolderCompareWindowController: NSWindowController, NSWindowDelegate {
    var onClose: ((FolderCompareWindowController) -> Void)?
    let content: FolderCompareViewController
    private static let size = WindowSizeMemory(key: "folderCompareWindowSize")

    init(folders: BothSides<URL?>, fileOperations: FileOperationCoordinator) {
        content = FolderCompareViewController(folders: folders, fileOperations: fileOperations)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.surface
        super.init(window: window)
        window.delegate = self
        window.contentViewController = content
        window.setContentSize(NSSize(width: 1000, height: 600))
        window.contentMinSize = NSSize(width: 720, height: 340)
        Self.size.restore(window)
        content.onFoldersChange = { [weak self] in self?.updateTitle() }
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    /// 창을 띄우고, 두 폴더가 다 있으면 바로 비교한다.
    func start() {
        showWindow(nil)
        window?.makeFirstResponder(content.results.tableView)
        content.compare()
    }

    /// 윈도우 메뉴에서 창을 구별할 수 있게 폴더 이름을 넣는다.
    private func updateTitle() {
        let names = [content.folders.left, content.folders.right].compactMap { $0?.lastPathComponent }
        window?.title = names.count == 2 ? "폴더 비교: \(names[0]) ↔ \(names[1])" : "폴더 비교"
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        window.map(Self.size.save)
    }

    func windowWillClose(_ notification: Notification) {
        window.map(Self.size.save)
        // 이미 큐에 넣은 복사는 계속한다. 진행 상황 창에서 멈출 수 있다.
        content.session.stop()
        onClose?(self)
    }
}
