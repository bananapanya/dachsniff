import AppKit
import Quartz
import DachsniffCore

/// 미리보기 패널(⇧⌘P): 칸 오른쪽에 붙어 지금 선택을 보여 준다.
///
/// - 파일 하나: Quick Look 미리보기(QLPreviewView. 그림은 큰 썸네일), 이름, 종류·크기, "정보"(생성일, 수정일, 최근 사용일,
///   그림이면 픽셀 크기, 다운로드 위치).
/// - 폴더 하나(선택이 없으면 지금 폴더): 큰 아이콘, 이름, 종류와 계산한 폴더 크기, "정보".
/// - 여러 개: 겹친 아이콘, 개수, 전체 크기(폴더는 계산해서 더한다).
/// 디스크 읽기는 모두 백그라운드에서 하고, 선택이 바뀌면 늦게 온 결과는 버린다.
final class PreviewPaneViewController: NSViewController {
    static let preferredWidth: CGFloat = 280

    private let scrollView = NSScrollView()
    private let content = PreviewPaneDocumentView()
    private let previewArea = NSView()
    private let imageView = NSImageView()
    private lazy var quickLookView: QLPreviewView? = {
        let preview = QLPreviewView(frame: .zero, style: .normal)
        preview?.autostarts = false
        preview?.shouldCloseWithWindow = true
        return preview
    }()
    private let nameLabel = NSTextField(wrappingLabelWithString: "")
    private let subtitleLabel = NSTextField(wrappingLabelWithString: "")
    private let infoStack = NSStackView()
    private let formatter = FileDetailsFormatter()

    private var generation = 0
    private var sizeTasks: [FolderSizeTask] = []
    private(set) var shownURLs: [URL] = []

    /// Quick Look 보기를 만든 적이 있는지. 지연 생성 속성을 정리할 때 새로 만들지 않기 위해 둔다.
    private var hasQuickLookView = false

    deinit {
        sizeTasks.forEach { $0.cancel() }
        // `close()`는 활성화되지 않은 보기에서 Quick Look이 멈추게(assert) 한다. 항목만 비운다
        // (`shouldCloseWithWindow`라 창이 닫힐 때 정리된다).
        if hasQuickLookView { quickLookView?.previewItem = nil }
    }

    // MARK: - 외부 인터페이스

    /// 선택을 보여 준다. `urls`가 비었으면 `folder` 자체를 보여 준다.
    func show(_ urls: [URL], folder: URL) {
        _ = view
        generation += 1
        sizeTasks.forEach { $0.cancel() }
        sizeTasks = []
        clearInfo()
        let targets = urls.isEmpty ? [folder] : urls
        shownURLs = targets
        if targets.count == 1 {
            showSingle(targets[0])
        } else {
            showMultiple(targets)
        }
    }

    // MARK: - 뷰 구성

    override func loadView() {
        scrollView.documentView = content
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .controlBackgroundColor
        view = scrollView
        view.frame = NSRect(x: 0, y: 0, width: Self.preferredWidth, height: 500)
        configureContent()
    }

    private func configureContent() {
        content.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyUpOrDown
        nameLabel.font = .boldSystemFont(ofSize: 15)
        nameLabel.alignment = .center
        nameLabel.maximumNumberOfLines = 4
        nameLabel.isSelectable = true
        subtitleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        infoStack.orientation = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 6

        for subview in [imageView] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            previewArea.addSubview(subview)
            pin(subview, to: previewArea)
        }

        let stack = NSStackView(views: [previewArea, nameLabel, subtitleLabel, infoStack])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        stack.setCustomSpacing(14, after: previewArea)
        stack.setCustomSpacing(16, after: subtitleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        let clip = scrollView.contentView
        let previewHeight = previewArea.heightAnchor.constraint(equalTo: previewArea.widthAnchor, multiplier: 0.85)
        previewHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: clip.topAnchor),
            content.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            content.widthAnchor.constraint(equalTo: clip.widthAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            previewArea.widthAnchor.constraint(equalTo: stack.widthAnchor),
            previewHeight,
            previewArea.heightAnchor.constraint(lessThanOrEqualToConstant: 360),
            nameLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            subtitleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            infoStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func pin(_ subview: NSView, to container: NSView) {
        NSLayoutConstraint.activate([
            subview.topAnchor.constraint(equalTo: container.topAnchor),
            subview.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            subview.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            subview.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
    }

    // MARK: - 항목 하나

    private func showSingle(_ url: URL) {
        let current = generation
        // 표시 이름은 디스크 읽기라 잠깐만 기다린다. 늦으면 파일 이름을 쓰고, 정보가 읽히면(`apply`) 바꾼다.
        nameLabel.stringValue = MetadataLookup.names.value(forPath: url.path) { url.lastPathComponent }
        subtitleLabel.stringValue = ""
        showImage(FilePreviewImages.icon(for: url))

        FileDetailsLoader.load(url) { [weak self] details in
            guard let self, self.generation == current else { return }
            guard let details else {
                self.subtitleLabel.stringValue = "정보를 읽을 수 없습니다."
                return
            }
            self.apply(details)
        }
    }

    private func apply(_ details: FileDetails) {
        let info = details.info
        nameLabel.stringValue = info.displayName
        subtitleLabel.stringValue = formatter.subtitle(info)
        if info.isDirectory && !info.isPackage {
            calculateFolderSizes([info.url]) { [weak self] totals in
                guard let self else { return }
                let size = self.formatter.size(totals.logicalBytes)
                self.subtitleLabel.stringValue = info.kind.isEmpty ? size : "\(info.kind) - \(size)"
            }
        } else if details.pixelSize != nil {
            showThumbnail(info.url)
        } else {
            showQuickLook(info.url)
        }
        addInfo(formatter.rows(details))
    }

    /// 그림은 Quick Look 보기 대신 큰 썸네일을 쓴다(더 빨리 뜨고, 확대·재생할 것이 없다).
    private func showThumbnail(_ url: URL) {
        let current = generation
        let side = max(previewArea.bounds.width, Self.preferredWidth) * 1.5
        let scale = view.window?.backingScaleFactor ?? 2
        FilePreviewImages.provider(url, CGSize(width: side, height: side), scale) { [weak self] image in
            guard let self, self.generation == current, let image else { return }
            self.imageView.image = image
        }
    }

    // MARK: - 여러 개

    private func showMultiple(_ urls: [URL]) {
        let current = generation
        nameLabel.stringValue = "\(urls.count)개 항목"
        subtitleLabel.stringValue = "크기 계산 중…"
        // 여러 항목 아이콘은 항목마다 디스크를 읽으므로 시스템의 "여러 문서" 그림을 쓴다.
        showImage(NSImage(named: NSImage.multipleDocumentsName) ?? FilePreviewImages.icon(for: urls[0]))

        FileDetailsLoader.loadSummary(urls) { [weak self] summary in
            guard let self, self.generation == current else { return }
            let fileCount = summary.count - summary.folderCount
            self.addInfo([
                FileDetailsFormatter.Row(title: "폴더", value: "\(summary.folderCount)개"),
                FileDetailsFormatter.Row(title: "파일", value: "\(fileCount)개"),
            ] + (summary.commonKind.map { [FileDetailsFormatter.Row(title: "종류", value: $0)] } ?? []))
            self.subtitleLabel.stringValue = "총 " + self.formatter.size(summary.totalSize)
            guard !summary.foldersNeedingSize.isEmpty else { return }
            self.calculateFolderSizes(summary.foldersNeedingSize) { [weak self] totals in
                guard let self else { return }
                self.subtitleLabel.stringValue = "총 " + self.formatter.size(summary.totalSize + totals.logicalBytes)
            }
        }
    }

    // MARK: - 폴더 크기

    /// 폴더들의 크기를 계산하며 합계를 계속 알린다. 선택이 바뀌면 취소된다.
    private func calculateFolderSizes(_ folders: [URL], update: @escaping (FolderSizeTotals) -> Void) {
        let current = generation
        var partial = [FolderSizeTotals](repeating: FolderSizeTotals(), count: folders.count)
        func report() {
            var sum = FolderSizeTotals()
            for totals in partial {
                sum.itemCount += totals.itemCount
                sum.logicalBytes += totals.logicalBytes
            }
            update(sum)
        }
        for (index, folder) in folders.enumerated() {
            let task = FolderSizeCalculator().start(folder, progressInterval: 0.25, onProgress: { [weak self] totals in
                guard self?.generation == current else { return }
                partial[index] = totals
                report()
            }, completion: { [weak self] result in
                guard self?.generation == current, case .finished(let totals) = result else { return }
                partial[index] = totals
                report()
            })
            sizeTasks.append(task)
        }
    }

    // MARK: - 표시 보조

    private func showImage(_ image: NSImage) {
        if hasQuickLookView {
            quickLookView?.previewItem = nil
            quickLookView?.removeFromSuperview()
        }
        imageView.isHidden = false
        imageView.image = image
    }

    private func showQuickLook(_ url: URL) {
        hasQuickLookView = true
        guard let quickLookView else { return }
        if quickLookView.superview == nil {
            quickLookView.translatesAutoresizingMaskIntoConstraints = false
            previewArea.addSubview(quickLookView)
            pin(quickLookView, to: previewArea)
        }
        quickLookView.previewItem = url as NSURL
        imageView.isHidden = true
    }

    private func clearInfo() {
        for view in infoStack.arrangedSubviews {
            infoStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func addInfo(_ rows: [FileDetailsFormatter.Row]) {
        clearInfo()
        guard !rows.isEmpty else { return }
        let separator = NSBox()
        separator.boxType = .separator
        let header = NSTextField(labelWithString: "정보")
        header.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let grid = FileDetailsGrid.make(rows)
        for view in [separator, header, grid] as [NSView] {
            infoStack.addArrangedSubview(view)
        }
        separator.widthAnchor.constraint(equalTo: infoStack.widthAnchor).isActive = true
        grid.widthAnchor.constraint(lessThanOrEqualTo: infoStack.widthAnchor).isActive = true
    }
}

/// 위에서부터 쌓는 문서 뷰.
final class PreviewPaneDocumentView: NSView {
    override var isFlipped: Bool { true }
}
