import AppKit
import DachsniffCore

// MARK: - 폴더 비교 창

extension WorkspaceCoordinator {
    /// 두 폴더를 비교하는 창을 연다. 없는 쪽은 창에서 고른다. 같은 폴더들을 비교하는 창이 있으면 그 창을 앞으로 가져온다.
    @discardableResult
    func compareFolders(_ folders: BothSides<URL?>) -> FolderCompareWindowController {
        if let existing = compareWindows.first(where: { $0.content.folders.map { $0?.path } == folders.map { $0?.path } }) {
            existing.window?.deminiaturize(nil)
            existing.showWindow(nil)
            return existing
        }
        let controller = FolderCompareWindowController(folders: folders, fileOperations: fileOperations)
        controller.content.onReveal = { [weak self] item, folder in self?.reveal(item, inPaneShowing: folder) }
        controller.onClose = { [weak self] closed in
            self?.compareWindows.removeAll { $0 === closed }
            // 닫기 처리가 끝날 때까지 살려 둔다.
            DispatchQueue.main.async { withExtendedLifetime(closed) {} }
        }
        if let front = compareWindows.last?.window ?? frontmostController?.window, let window = controller.window {
            window.setFrameOrigin(NSPoint(x: front.frame.midX - window.frame.width / 2, y: front.frame.midY - window.frame.height / 2))
            Self.cascade(window, from: WindowFrame(window.frame), in: (front.screen ?? .main)?.visibleFrame ?? window.frame)
        } else {
            controller.window?.center()
        }
        compareWindows.append(controller)
        controller.start()
        return controller
    }

    /// 맨 앞 탐색 창에 `folder` 안을 보고 있는 패널이 있으면 그 패널에서, 없으면 활성 패널에서 보여 준다.
    /// 양쪽 폴더를 나란히 열어 둔 채로 비교하면 저마다 제 패널에서 열린다.
    private func reveal(_ item: URL, inPaneShowing folder: URL) {
        // 패널에 연 폴더로 비교를 시작하므로 경로 글자만 견준다. 응답 없는 볼륨에서 링크를 풀다 멈추지 않게 한다.
        if let controller = frontmostController,
           let pane = controller.layout.panes.first(where: {
               FolderCompareViewController.isInside($0.selectedTab.url.path, folder.path)
           }) {
            controller.update { $0.activatePane(pane.id) }
        }
        reveal(item)
    }
}
