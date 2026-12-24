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
            self?.perform(.rename(item.url, to: name)) { result in
                // 목록이 그대로라 다시 그리지 않으므로, 칸에 남은 새 이름은 여기서 되돌린다.
                if result.resultURLs.isEmpty { self?.interactions.renameController.restoreName(of: item) }
            }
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
    func perform(
        _ operation: FileOperation, renameResult: Bool = false, completion: ((FileOperationResult) -> Void)? = nil
    ) {
        guard let fileOperations else {
            NSSound.beep()
            return
        }
        let select = resultSelector(rename: renameResult)
        fileOperations.perform(operation, window: view.window) { result in
            completion?(result)
            select(result)
        }
    }

    /// 작업을 시작할 때 만들어 두고 끝나면 부른다. 그 사이 사용자가 다른 항목을 골랐으면 그 선택을 건드리지 않는다.
    func resultSelector(rename: Bool = false) -> (FileOperationResult) -> Void {
        let mayReplace = selectionGuard(from: activeView.selectedItems)
        return { [weak self] result in
            if mayReplace() { self?.selectResults(result.resultURLs, rename: rename) }
        }
    }

    /// 지금 선택에서 새로 고른 것이 없는지 나중에 묻는다. 화면이 스스로 고른 항목은 사용자가 고른 것으로 치지 않는다.
    /// 필터를 입력하는 중이면 고르지 않는다(결과를 보이려고 필터를 닫으면 입력하던 글자를 잃는다).
    /// - Parameter chosen: 작업의 결과를 고를 때는 작업을 시작할 때 고른 항목. 이동할 때(nil)는 지금 폴더에서 고른 것만 친다.
    ///   다른 폴더로 가는 중이면 화면에는 아직 앞 폴더가 있고, 거기서 고른 것은 상관없다.
    func selectionGuard(from chosen: [FileItem]? = nil) -> () -> Bool {
        let before = Set((chosen ?? (hasCurrentListing ? activeView.selectedItems : [])).map(\.url.path))
        return { [weak self] in
            guard let self, self.folderFilter?.containsFirstResponder != true else { return false }
            return self.activeView.selectedItems.allSatisfy { before.contains($0.url.path) || self.resultSelection.contains($0.url.path) }
        }
    }

    /// 폴더를 처음 보일 때 화면이 스스로 고른 것(갤러리의 첫 항목, 컬럼 보기가 표시하는 상위 폴더)을 적어 둔다.
    func noteAutomaticSelection() {
        resultSelection = Set(activeView.selectedItems.map(\.url.path))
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
        // 열쇠를 만들려면 디스크에서 링크를 풀어야 한다. 결과 수만 개도 대개 폴더 하나에 있으므로 폴더마다 한 번만 만든다.
        var parentKeys: [String: String] = [:]
        func parentKey(_ url: URL) -> String {
            let parent = url.deletingLastPathComponent()
            if let known = parentKeys[parent.path] { return known }
            let key = FileOperationCoordinator.folderKey(parent)
            parentKeys[parent.path] = key
            return key
        }
        let visible = urls.filter { shownKeys.contains(parentKey($0)) }
        guard let first = visible.first else { return }
        closeFolderFilter(restoreSelection: false)
        // 컬럼 보기에서는 결과가 든 컬럼 하나에서 고른다.
        let parent = parentKey(first)
        let siblings = visible.filter { parentKey($0) == parent }
        pendingSelection = (siblings, rename, selectionGuard(from: activeView.selectedItems))
        if let columns = columnView {
            columns.reloadColumn(first.deletingLastPathComponent())
            applyPendingSelection()
        } else {
            reload()
        }
    }

    /// 목록을 반영한 뒤 부른다. 기다리던 항목이 목록에 있으면 선택한다.
    func applyPendingSelection() {
        // 다른 폴더를 읽는 동안 남아 있는 앞 폴더의 목록에서는 고르지 않는다. 거기 남은 선택을 새로 고른 것으로 보지도 않는다.
        guard let pending = pendingSelection, hasCurrentListing || columnView != nil else { return }
        guard pending.isWanted() else {
            pendingSelection = nil
            return
        }
        guard activeView.select(pending.urls) else { return }
        pendingSelection = nil
        resultSelection = Set(pending.urls.map(\.path))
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
        let nested = (activeView as? FileListViewController)?.expandedFolders ?? []
        let changed = (columnView?.columnDirectories ?? [currentURL] + nested)
            .filter { keys.contains(FileOperationCoordinator.folderKey($0)) }
        guard !changed.isEmpty, !defersListing() else { return }
        if let columns = columnView {
            changed.forEach(columns.reloadColumn)
            return
        }
        // 변경된 하위 폴더만 갱신한다. 펼쳐 둔 다른 폴더는 다시 읽지 않는다.
        for url in changed where url != currentURL {
            (activeView as? FileListViewController)?.reloadChild(url)
        }
        guard changed.contains(currentURL) else { return }
        statusBar.loadVolume(for: currentURL)
        refreshFolder()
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
