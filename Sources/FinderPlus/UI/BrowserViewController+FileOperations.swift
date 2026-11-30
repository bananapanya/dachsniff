import AppKit
import FinderPlusCore

// MARK: - 파일 작업 연결
//
// - 작업은 앱 전체의 `FileOperationCoordinator`로 큐에 넣는다.
// - 작업이 끝나면 이 화면이 그 폴더를 보고 있을 때 다시 읽는다(어느 창·탭에서 한 작업이든).
// - 이 화면에서 시작한 작업의 결과 항목이 이 폴더에 생기면, 목록에 나타난 뒤 선택한다.
//   검색 결과를 보는 중이면 결과 항목을 검색 결과에 더하고 선택한다(`+Search.swift`).

extension BrowserViewController {
    /// `fileOperations`가 정해질 때 부른다. 바뀐 폴더 알림과 잘라내기 표시 변경을 구독한다.
    func observeFileOperations() {
        fileObservations = []
        guard let fileOperations else { return }
        fileObservations.append(fileOperations.observeChangedFolders { [weak self] keys in
            self?.reloadIfShowing(keys)
        })
        fileObservations.append(NotificationObservation(
            name: PasteboardService.cutDidChangeNotification, object: fileOperations.pasteboard
        ) { [weak self] in
            self?.fileList.refreshCutState()
        })
    }

    func bindFileList() {
        fileList.onRename = { [weak self] item, name in
            self?.perform(.rename(item.url, to: name))
        }
        fileList.onDropFiles = { [weak self] urls, folder, intent in
            self?.transfer(urls, into: folder, intent: intent)
        }
        fileList.onDragToTrash = { [weak self] urls in
            self?.perform(.moveToTrash(urls))
        }
        fileList.onDragMovedOutside = { [weak self] in
            self?.reload()
        }
        fileList.isCut = { [weak self] url in
            self?.fileOperations?.pasteboard.isCut(url) ?? false
        }
    }

    // MARK: - 작업

    /// 작업을 큐에 넣는다. 끝나면 결과 중 이 화면의 폴더에 있는 항목을 선택하고,
    /// `renameResult`면 첫 항목의 이름 편집을 시작한다(새 폴더).
    func perform(_ operation: FileOperation, renameResult: Bool = false) {
        guard let fileOperations else {
            NSSound.beep()
            return
        }
        fileOperations.perform(operation, window: view.window) { [weak self] result in
            self?.selectResults(result.resultURLs, rename: renameResult)
        }
    }

    /// 붙여넣기·끌어 놓기: `folder` 안으로 복사하거나 옮긴다.
    func transfer(_ urls: [URL], into folder: URL, intent: TransferIntent) {
        guard !urls.isEmpty else { return }
        perform(.transfer(urls, into: folder, intent: intent))
    }

    /// 결과 항목 중 이 화면의 폴더에 있는 것을, 다시 읽은 목록에 나타나면 선택한다.
    func selectResults(_ urls: [URL], rename: Bool) {
        guard !isShowingSearchResults else {
            selectSearchResults(urls, rename: rename)
            return
        }
        let here = FileOperationCoordinator.folderKey(currentURL)
        let visible = urls.filter { FileOperationCoordinator.folderKey($0.deletingLastPathComponent()) == here }
        guard !visible.isEmpty else { return }
        pendingSelection = (visible, rename)
        reload()
    }

    /// 목록을 반영한 뒤 부른다. 기다리던 항목이 목록에 있으면 선택한다.
    func applyPendingSelection() {
        guard let pending = pendingSelection, fileList.select(pending.urls) else { return }
        pendingSelection = nil
        if pending.rename, let url = pending.urls.first {
            fileList.beginRenaming(url)
        }
    }

    /// 결과 모드에서는 어느 폴더가 바뀌었든 사라진 결과만 뺀다(결과는 여러 폴더에 흩어져 있다).
    private func reloadIfShowing(_ keys: Set<String>) {
        if isShowingSearchResults {
            search.prune()
            return
        }
        guard keys.contains(FileOperationCoordinator.folderKey(currentURL)) else { return }
        reload()
    }
}

/// 블록으로 등록한 알림 구독. 해제되면 구독을 끝낸다.
final class NotificationObservation {
    private let center: NotificationCenter
    private let token: NSObjectProtocol

    init(
        name: Notification.Name,
        object: Any?,
        center: NotificationCenter = .default,
        handler: @escaping () -> Void
    ) {
        self.center = center
        token = center.addObserver(forName: name, object: object, queue: .main) { _ in handler() }
    }

    deinit {
        center.removeObserver(token)
    }
}
