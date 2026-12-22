import AppKit
import DachsniffCore

/// 용량 변화 기능의 입구. 하루 한 번의 기록을 시작하고, 창은 처음 열 때 하나 만든다. 메인 스레드에서 쓴다.
final class FolderSizeChangesPresenter {
    private let history: FolderSizeHistoryService
    private let coordinator: WorkspaceCoordinator
    private(set) var window: FolderSizeChangesWindowController?

    init(history: FolderSizeHistoryService, coordinator: WorkspaceCoordinator) {
        self.history = history
        self.coordinator = coordinator
        history.start()
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        window.show()
    }

    private func makeWindow() -> FolderSizeChangesWindowController {
        let window = FolderSizeChangesWindowController(model: FolderSizeChangesModel(history: history))
        window.content.onOpenFolder = { [coordinator] in coordinator.openFolder($0) }
        window.content.onReveal = { [coordinator] in coordinator.reveal($0) }
        return window
    }
}
