import AppKit
import Quartz
import DachsniffCore

/// 미리보기 패널(⇧⌘P): 칸 오른쪽에 붙어 지금 선택을 보여 준다.
///
/// - 파일 하나: Quick Look 미리보기(QLPreviewView. 그림은 큰 썸네일), 이름, 종류·크기, "정보"(생성일, 수정일, 최근 사용일,
///   그림이면 픽셀 크기, 다운로드 위치).
/// - 폴더 하나(선택이 없으면 지금 폴더): 큰 아이콘, 이름, 종류, "정보".
/// - 여러 개: 겹친 아이콘, 개수, 목록에서 이미 아는 크기 합.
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
    private var thumbnailRequest: ThumbnailRequest?
    private(set) var shownURLs: [URL] = []
    private var shownItems: [FileItem] = []

    /// Quick Look 보기를 만든 적이 있는지. 지연 생성 속성을 정리할 때 새로 만들지 않기 위해 둔다.
    private var hasQuickLookView = false

    deinit {
        // `close()`는 활성화되지 않은 보기에서 Quick Look이 멈추게(assert) 한다. 항목만 비운다
        // (`shouldCloseWithWindow`라 창이 닫힐 때 정리된다).
        if hasQuickLookView { quickLookView?.previewItem = nil }
    }

    // MARK: - 외부 인터페이스

    /// 선택을 보여 준다. `items`가 비었으면 `folder` 자체를 보여 준다. 이미 보여 준 것과 같으면 아무것도 하지 않고,
    /// 같은 파일의 내용만 바뀌었으면 새 정보가 올 때까지 앞의 것을 둔다.
    func show(_ items: [FileItem], folder: URL) {
        _ = view
        let urls = items.isEmpty ? [folder] : items.map(\.url)
        guard urls != shownURLs || items != shownItems else { return }
        let isUpdate = urls == shownURLs && urls.count == 1
        generation += 1
        thumbnailRequest = nil
        shownURLs = urls
        shownItems = items
        if isUpdate { return loadDetails(urls[0]) }
        clearInfo()
        if items.count > 1 {
            showMultiple(items)
        } else {
            showSingle(urls[0])
        }
    }

    // MARK: - 뷰 구성

    override func loadView() {
        scrollView.documentView = content
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.content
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
        // 표시 이름은 디스크 읽기라 잠깐만 기다린다. 늦으면 파일 이름을 쓰고, 정보가 읽히면(`apply`) 바꾼다.
        nameLabel.stringValue = MetadataLookup.names.value(forPath: url.path) { url.lastPathComponent }
        subtitleLabel.stringValue = ""
        showImage(FilePreviewImages.icon(for: url))
        loadDetails(url)
    }

    private func loadDetails(_ url: URL) {
        let current = generation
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
        if !info.isDirectory || info.isPackage {
            if details.pixelSize != nil {
                showThumbnail(info)
            } else {
                showQuickLook(info.url)
            }
        }
        addInfo(formatter.rows(details))
    }

    /// 그림은 Quick Look 보기 대신 큰 썸네일을 쓴다(더 빨리 뜨고, 확대·재생할 것이 없다).
    private func showThumbnail(_ info: FileInfo) {
        let current = generation
        let side = max(previewArea.bounds.width, Self.preferredWidth) * 1.5
        let scale = view.window?.backingScaleFactor ?? 2
        let item = FileItem(url: info.url, name: info.fileName, isDirectory: info.isDirectory,
                            isPackage: info.isPackage, size: info.size, modifiedAt: info.modifiedAt, createdAt: info.createdAt)
        thumbnailRequest = FilePreviewImages.request(item, side: side, scale: scale) { [weak self] image in
            guard let self, self.generation == current else { return }
            self.imageView.image = image
        }
    }

    // MARK: - 여러 개

    /// 대량 선택도 이미 읽은 정보만 쓴다. 폴더 내부까지 세는 작업은 정보 창에서만 한다.
    private func showMultiple(_ items: [FileItem]) {
        nameLabel.stringValue = "\(BrowserStatusText.count(items.count))개 항목"
        subtitleLabel.stringValue = BrowserStatusText.selectedBytes(items).map { "총 " + formatter.size($0) } ?? ""
        showImage(NSImage(named: NSImage.multipleDocumentsName) ?? FilePreviewImages.icon(for: items[0].url))
        let folders = items.lazy.filter(\.isDirectory).count
        var rows = [
            FileDetailsFormatter.Row(title: "폴더", value: "\(folders)개"),
            FileDetailsFormatter.Row(title: "파일", value: "\(items.count - folders)개"),
        ]
        if let kind = items.first?.kind, !kind.isEmpty, items.allSatisfy({ $0.kind == kind }) {
            rows.append(.init(title: "종류", value: kind))
        }
        addInfo(rows)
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
        if quickLookView.previewItem?.previewItemURL == url {
            quickLookView.refreshPreviewItem()
        } else {
            quickLookView.previewItem = url as NSURL
        }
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
