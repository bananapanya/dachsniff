import AppKit
import DachsniffCore

// MARK: - 파일 작업 연결
//
// - 작업은 앱 전체의 `FileOperationCoordinator`로 큐에 넣는다.
// - 작업이 끝나면 이 화면이 그 폴더를 보고 있을 때 다시 읽는다(어느 창·탭에서 한 작업이든). 실시간 갱신(`+LiveRefresh`)이
//   먼저 반영하는 경우가 많지만, FSEvents가 오지 않는 볼륨을 위해 남겨 둔다. 다시 읽어도 바뀐 것이 없으면 화면은 그대로다.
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
            self?.activeView.refreshCutState()
        })
    }

    /// 모든 보기 방식이 같이 쓰는 파일 조작 연결을 파일 작업에 잇는다(한 번).
    func bindInteractions() {
        interactions.onRename = { [weak self] item, name in
            self?.perform(.rename(item.url, to: name))
        }
        interactions.onDropFiles = { [weak self] urls, folder, intent in
            self?.transfer(urls, into: folder, intent: intent)
        }
        interactions.onDragToTrash = { [weak self] urls in
            self?.perform(.moveToTrash(urls))
        }
        interactions.onDragMovedOutside = { [weak self] in
            self?.reload()
        }
        interactions.isCut = { [weak self] url in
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

    /// 결과 항목 중 이 화면의 폴더(컬럼 보기면 보이는 컬럼의 폴더)에 있는 것을, 다시 읽은 목록에 나타나면 선택한다.
    func selectResults(_ urls: [URL], rename: Bool) {
        guard !isShowingSearchResults else {
            selectSearchResults(urls, rename: rename)
            return
        }
        let nested = (activeView as? FileListViewController)?.expandedFolders ?? []
        let folders = columnView?.columnDirectories ?? ([currentURL] + nested)
        let shownKeys = Set(folders.map(FileOperationCoordinator.folderKey))
        let visible = urls.filter { shownKeys.contains(FileOperationCoordinator.folderKey($0.deletingLastPathComponent())) }
        guard let first = visible.first else { return }
        closeFolderFilter(restoreSelection: false)
        // 컬럼 보기에서는 결과가 든 컬럼 하나에서 고른다.
        let parent = FileOperationCoordinator.folderKey(first.deletingLastPathComponent())
        let siblings = visible.filter { FileOperationCoordinator.folderKey($0.deletingLastPathComponent()) == parent }
        pendingSelection = (siblings, rename)
        if let columns = columnView {
            columns.reloadColumn(first.deletingLastPathComponent())
            applyPendingSelection()
        } else {
            reload()
        }
    }

    /// 목록을 반영한 뒤 부른다. 기다리던 항목이 목록에 있으면 선택한다.
    func applyPendingSelection() {
        guard let pending = pendingSelection, activeView.select(pending.urls) else { return }
        pendingSelection = nil
        if pending.rename, let url = pending.urls.first {
            activeView.beginRenaming(url)
        }
    }

    /// 결과 모드에서는 어느 폴더가 바뀌었든 사라진 결과만 뺀다(결과는 여러 폴더에 흩어져 있다).
    /// 컬럼 보기는 바뀐 폴더의 컬럼만 다시 읽는다.
    private func reloadIfShowing(_ keys: Set<String>) {
        if isShowingSearchResults {
            search.prune()
            return
        }
        if let columns = columnView {
            for directory in columns.columnDirectories where keys.contains(FileOperationCoordinator.folderKey(directory)) {
                columns.reloadColumn(directory)
            }
            return
        }
        if let list = activeView as? FileListViewController {
            for url in list.expandedFolders where keys.contains(FileOperationCoordinator.folderKey(url)) {
                list.reloadChild(url)
            }
        }
        guard keys.contains(FileOperationCoordinator.folderKey(currentURL)) else { return }
        // 위에서 변경된 하위 폴더만 갱신했다. 펼쳐 둔 다른 폴더는 다시 읽지 않는다.
        statusBar.loadVolume(for: currentURL)
        loadFolder()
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

    /// 알림 내용(userInfo)이 필요할 때.
    init(
        name: Notification.Name,
        object: Any?,
        center: NotificationCenter = .default,
        receiving handler: @escaping (Notification) -> Void
    ) {
        self.center = center
        token = center.addObserver(forName: name, object: object, queue: .main, using: handler)
    }

    deinit {
        center.removeObserver(token)
    }
}
