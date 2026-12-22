import AppKit
import DachsniffCore

/// 여러 항목을 한 창에 요약한다(Finder의 "요약 정보 가져오기"): 개수, 종류, 크기 합계(폴더 포함), 위치,
/// 모든 항목에 있는 태그(편집하면 모두에 적용), 잠금·숨김(일부만 켜져 있으면 혼합 상태).
final class InfoSummaryWindowController: InfoWindowBase {
    let urls: [URL]

    private let header = InfoHeaderView()
    private let tags = TagTokenFieldController()
    private let kindField = InfoForm.value()
    private let sizeField = InfoForm.value()
    private let locationField = InfoForm.value()
    private lazy var lockedBox = InfoForm.checkbox("잠금", target: self, action: #selector(lockedClicked))
    private lazy var hiddenBox = InfoForm.checkbox("숨김", target: self, action: #selector(hiddenClicked))

    private let queue = DispatchQueue(label: "local.dachsniff.info-summary", qos: .userInitiated)
    private let folderSize = FolderSizeAggregator()
    private var infos: [FileInfo] = []
    private var summary: FileInfoSummary?
    private var generation = 0
    private var observers: [NSObjectProtocol] = []

    init(urls: [URL]) {
        self.urls = urls
        super.init(title: "항목 \(urls.count)개 정보")
        lockedBox.allowsMixedState = true
        hiddenBox.allowsMixedState = true
        let checkboxes = NSStackView(views: [lockedBox, hiddenBox])
        checkboxes.spacing = 12
        let grid = InfoForm.grid([
            ("종류", kindField), ("크기", sizeField), ("위치", locationField), ("", checkboxes),
        ])
        install([header, tags.tokenField, InfoSectionView(title: "일반", key: "summary-general", content: grid)])

        tags.onChange = { [weak self] added, removed in
            guard let self else { return }
            TagCenter.shared.apply(adding: added, removing: removed, to: self.urls, errorWindow: self.window) { _ in
                self.reload()
            }
        }
        folderSize.onUpdate = { [weak self] totals, finished in
            self?.lastFolderTotals = (totals, finished)
            self?.showLastFolderSize()
        }
        observers = observeChanges(for: { [urls] in urls }, reload: { [weak self] in self?.reload() })

        header.update(icon: Self.icon, name: "항목 \(urls.count)개",
                      size: "", subtitle: "정보를 읽는 중…")
        fitToContent()
        reload()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func reload() {
        generation += 1
        let current = generation
        let urls = urls
        queue.async { [weak self] in
            let infos = FileInfoLoader().load(urls).infos
            let selection = TagSelection(urls.map { TagService().tags(of: $0) })
            DispatchQueue.main.async {
                guard let self, current == self.generation else { return }
                self.apply(infos, tags: selection)
            }
        }
    }

    private func apply(_ infos: [FileInfo], tags selection: TagSelection) {
        let isFirstLoad = summary == nil
        let summary = FileInfoSummary(infos)
        self.infos = infos
        self.summary = summary

        let title = InfoText.summaryTitle(count: summary.count, folderCount: summary.folderCount)
        let missing = urls.count - infos.count
        header.update(icon: Self.icon, name: title, size: "",
                      subtitle: missing > 0 ? "\(missing)개 항목을 찾을 수 없습니다." : "")
        tags.setTags(selection.commonTags)
        kindField.stringValue = summary.commonKind ?? "여러 종류"
        let location = InfoText.commonParentPath(infos.map(\.url))
        locationField.stringValue = location.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "여러 위치"
        lockedBox.state = Self.state(infos.map(\.isLocked))
        hiddenBox.state = Self.state(infos.map(\.isHidden))

        // 폴더 크기는 처음 한 번만 세고, 다시 읽을 때는 그 값에 새로 읽은 파일 크기를 더해 보여준다.
        if isFirstLoad { folderSize.start(summary.foldersNeedingSize) } else { showLastFolderSize() }
        fitToContent()
    }

    private static var icon: NSImage? { NSImage(named: NSImage.multipleDocumentsName) }

    private var lastFolderTotals: (FolderSizeTotals, Bool)?

    private func showLastFolderSize() {
        guard let (totals, finished) = lastFolderTotals else { return }
        showSize(folders: totals, finished: finished)
    }

    private func showSize(folders: FolderSizeTotals, finished: Bool) {
        guard let summary else { return }
        // 폴더 자신의 항목 수도 센다(Finder 요약과 같게 선택한 항목 + 폴더 안 항목).
        let logical = summary.totalSize + folders.logicalBytes
        let onDisk = summary.totalSizeOnDisk + folders.bytesOnDisk
        var long = InfoText.sizeDescription(logical: logical, onDisk: onDisk, itemCount: summary.count + folders.itemCount)
        var short = InfoText.shortSize(logical)
        if !finished {
            long = "계산 중… " + long
            short += "…"
        }
        sizeField.stringValue = long
        header.updateSize(short)
        fitToContent()
    }

    private static func state(_ values: [Bool]) -> NSControl.StateValue {
        if values.allSatisfy({ $0 }) && !values.isEmpty { return .on }
        return values.contains(true) ? .mixed : .off
    }

    // MARK: - 편집

    @objc private func lockedClicked() {
        // 혼합·꺼짐에서 누르면 모두 켜고, 모두 켜져 있으면 끈다.
        let lock = !infos.allSatisfy(\.isLocked)
        edit { try $0.setLocked(lock, at: $1) }
    }

    @objc private func hiddenClicked() {
        let hide = !infos.allSatisfy(\.isHidden)
        edit { try $0.setHidden(hide, at: $1) }
    }

    private func edit(_ change: @escaping (FileAttributeEditor, URL) throws -> Void) {
        let targets = infos.map(\.url)
        PendingMetadataWrites.run(on: queue) { [weak self] in
            let editor = FileAttributeEditor()
            var changed: [URL] = []
            var errors: [Error] = []
            for url in targets {
                do { try change(editor, url); changed.append(url) } catch { errors.append(error) }
            }
            DispatchQueue.main.async {
                if !changed.isEmpty {
                    NotificationCenter.default.post(
                        name: InfoWindowPresenter.attributesDidChangeNotification, object: self,
                        userInfo: [InfoWindowPresenter.changedURLsKey: changed])
                }
                ErrorPresenter.present(errors, in: self?.window)
                self?.reload()
            }
        }
    }

    override func windowDidBecomeKey(_ notification: Notification) {
        if summary != nil { reload() }
    }

    override func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        folderSize.cancel()
        super.windowWillClose(notification)
    }
}
