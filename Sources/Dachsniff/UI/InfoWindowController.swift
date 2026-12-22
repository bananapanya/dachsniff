import AppKit
import DachsniffCore

/// 항목 하나의 정보 가져오기 창. 띄우려면 `InfoWindowPresenter.shared.show(for:)`를 쓴다.
///
/// 정보는 백그라운드에서 읽고, 폴더 크기는 세는 동안 늘어나는 값을 보여준다.
/// 바꾼 값은 `FileAttributeEditor`·`TagCenter`로 적용하고, 실패하면 오류를 시트로 띄운 뒤 실제 값으로 되돌린다.
final class InfoWindowController: InfoWindowBase {
    let url: URL

    private struct Snapshot {
        let info: FileInfo
        let tags: [FinderTag]
        let cloud: CloudSyncInfo
    }

    private let header = InfoHeaderView()
    private let tags = TagTokenFieldController()
    private let general = InfoGeneralSection()
    private let more = InfoMoreSection()
    private let name = InfoNameSection()
    private let comment = InfoCommentSection()
    private let permissions = InfoPermissionsSection()
    private lazy var moreSection = InfoSectionView(title: "추가 정보", key: "more", content: more)
    private lazy var sections: [NSView] = [
        InfoSectionView(title: "일반", key: "general", content: general),
        moreSection,
        InfoSectionView(title: "이름 및 확장자", key: "name", content: name),
        InfoSectionView(title: "설명", key: "comment", content: comment),
        InfoSectionView(title: "공유 및 권한", key: "permissions", content: permissions),
    ]

    private let queue = DispatchQueue(label: "local.dachsniff.info", qos: .userInitiated)
    private let folderSize = FolderSizeAggregator()
    private var snapshot: Snapshot?
    private var generation = 0
    private var observers: [NSObjectProtocol] = []

    init(url: URL) {
        self.url = url
        // 표시 이름은 디스크 읽기라 백그라운드에서 읽은 정보(`apply`)로 바꾼다.
        super.init(title: "\(url.lastPathComponent) 정보")
        install([header, tags.tokenField] + sections)
        connectActions()
        observers = observeChanges(for: { [url] in [url] }, reload: { [weak self] in self?.reload() })
        header.update(icon: FilePreviewImages.icon(for: url), name: url.lastPathComponent,
                      size: "", subtitle: "정보를 읽는 중…")
        sections.forEach { $0.isHidden = true }
        tags.tokenField.isHidden = true
        fitToContent()
        reload()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - 읽기

    /// 정보를 다시 읽는다. 폴더 크기는 처음 한 번만 센다.
    func reload() {
        generation += 1
        let current = generation
        let url = url
        queue.async { [weak self] in
            let result = Result { () throws -> Snapshot in
                let info = try FileInfoLoader().load(url)
                return Snapshot(info: info, tags: TagService().tags(of: url), cloud: CloudSyncReader().status(of: url))
            }
            DispatchQueue.main.async {
                guard let self, current == self.generation else { return }
                self.apply(result)
            }
        }
    }

    private func apply(_ result: Result<Snapshot, Error>) {
        guard case .success(let snapshot) = result else {
            header.update(icon: FilePreviewImages.icon(for: url), name: url.lastPathComponent,
                          size: "", subtitle: "항목을 찾을 수 없습니다.")
            sections.forEach { $0.isHidden = true }
            tags.tokenField.isHidden = true
            folderSize.cancel()
            fitToContent()
            return
        }
        let isFirstLoad = self.snapshot == nil
        self.snapshot = snapshot
        let info = snapshot.info
        window?.title = "\(info.displayName) 정보"
        header.update(icon: FilePreviewImages.icon(for: url), name: info.displayName,
                      size: "", subtitle: "수정일: \(InfoForm.date(info.modifiedAt))")
        tags.setTags(snapshot.tags)
        general.update(info, cloud: snapshot.cloud)
        more.update(info)
        name.update(info)
        comment.update(info.comment)
        permissions.update(info)

        sections.forEach { $0.isHidden = false }
        moreSection.isHidden = !more.hasContent
        tags.tokenField.isHidden = false
        if info.needsFolderSize {
            if isFirstLoad { folderSize.start([url]) } else if !folderSize.isRunning { showLastFolderSize() }
        } else {
            showSize(logical: info.size ?? 0, onDisk: info.sizeOnDisk, itemCount: nil, finished: true)
        }
        fitToContent()
    }

    // MARK: - 크기

    private var lastFolderTotals: (FolderSizeTotals, Bool)?

    private func showLastFolderSize() {
        guard let (totals, finished) = lastFolderTotals else { return }
        showSize(logical: totals.logicalBytes, onDisk: totals.bytesOnDisk, itemCount: totals.itemCount,
                 finished: finished, unreadable: totals.unreadableCount)
    }

    private func showSize(logical: Int64, onDisk: Int64?, itemCount: Int?, finished: Bool, unreadable: Int = 0) {
        var long = InfoText.sizeDescription(logical: logical, onDisk: onDisk, itemCount: itemCount)
        var short = InfoText.shortSize(logical)
        if !finished {
            long = "계산 중… " + long
            short += "…"
        } else if unreadable > 0 {
            long += "(읽지 못한 항목 \(unreadable)개 제외)"
        }
        header.updateSize(short)
        general.updateSize(long)
        // 크기 문구가 길어져 줄이 늘 수 있다.
        if snapshot != nil { fitToContent() }
    }

    // MARK: - 편집

    private func connectActions() {
        folderSize.onUpdate = { [weak self] totals, finished in
            self?.lastFolderTotals = (totals, finished)
            self?.showLastFolderSize()
        }
        general.onLockedChange = { [weak self] locked in self?.edit { try $0.setLocked(locked, at: $1) } }
        general.onHiddenChange = { [weak self] hidden in self?.edit { try $0.setHidden(hidden, at: $1) } }
        general.onCloudAction = { [weak self] action in self?.perform(action) }
        name.onExtensionHiddenChange = { [weak self] hidden in self?.edit { try $0.setExtensionHidden(hidden, at: $1) } }
        comment.onCommit = { [weak self] text in self?.edit { try $0.setComment(text, at: $1) } }
        permissions.onAccessChange = { [weak self] permissionClass, access in
            guard let self, let info = self.snapshot?.info, let current = info.permissions else { return }
            let updated = current.setting(access, for: permissionClass, isDirectory: info.isDirectory)
            self.edit { try $0.setPermissions(updated, at: $1) }
        }
        tags.onChange = { [weak self] added, removed in
            guard let self else { return }
            TagCenter.shared.apply(adding: added, removing: removed, to: [self.url], errorWindow: self.window) { _ in
                self.reload()
            }
        }
    }

    /// 백그라운드에서 속성을 바꾸고, 알림을 보낸 뒤 다시 읽는다. 실패하면 오류를 띄운다.
    private func edit(_ change: @escaping (FileAttributeEditor, URL) throws -> Void) {
        run { try change(FileAttributeEditor(), $0) }
    }

    private func perform(_ action: InfoGeneralSection.CloudAction) {
        switch action {
        case .download: run { try CloudSyncReader().requestDownload(of: $0) }
        case .evict: run { try CloudSyncReader().evict($0) }
        }
    }

    private func run(_ operation: @escaping (URL) throws -> Void) {
        let url = url
        PendingMetadataWrites.run(on: queue) { [weak self] in
            let result = Result { try operation(url) }
            DispatchQueue.main.async {
                // 창을 닫으며 저장한 경우에도 알림과 오류는 전한다.
                switch result {
                case .success:
                    NotificationCenter.default.post(
                        name: InfoWindowPresenter.attributesDidChangeNotification, object: self,
                        userInfo: [InfoWindowPresenter.changedURLsKey: [url]])
                case .failure(let error):
                    ErrorPresenter.present([error], in: self?.window)
                }
                self?.reload()
            }
        }
    }

    // MARK: - 창

    override func windowDidBecomeKey(_ notification: Notification) {
        // 다른 앱에서 바뀌었을 수 있으므로 앞으로 올 때마다 다시 읽는다.
        if snapshot != nil { reload() }
    }

    override func windowWillClose(_ notification: Notification) {
        // 입력 중이던 설명을 저장한다. 창이 닫혀도 작업은 큐에서 끝난다.
        window?.makeFirstResponder(nil)
        comment.commitIfNeeded()
        folderSize.cancel()
        super.windowWillClose(notification)
    }
}
