import AppKit
import Quartz
import DachsniffCore

/// 갤러리 보기 위쪽의 큰 미리보기.
///
/// 큰 썸네일(없으면 아이콘)을 바로 보여 주고, 폴더가 아니면 잠시 뒤 Quick Look 미리보기(`QLPreviewView`)를 그 위에 얹는다.
/// 화살표로 빠르게 넘길 때 Quick Look을 매번 띄우지 않도록 마지막 선택에만 띄운다.
final class GalleryPreviewView: NSView {
    /// false면 Quick Look 미리보기 없이 썸네일만 보여 준다.
    var usesQuickLook = true {
        didSet { if !usesQuickLook { hideQuickLook() } }
    }

    private let thumbnails: ThumbnailCache
    private let imageView = NSImageView()
    private var quickLookView: QLPreviewView?
    private var request: ThumbnailRequest?
    private var item: FileItem?
    /// 지금 이미지의 픽셀 단계. 크기가 바뀌어 단계가 달라지면 다시 고른다.
    private var shownBucket = 0
    private let quickLookDebouncer = Debouncer(delay: 0.15)

    init(thumbnails: ThumbnailCache) {
        self.thumbnails = thumbnails
        super.init(frame: .zero)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 보여 줄 항목. nil이면 비운다.
    func show(_ item: FileItem?) {
        let changed = item?.url != self.item?.url || item?.modifiedAt != self.item?.modifiedAt
        self.item = item
        guard changed else { return }
        shownBucket = 0
        loadImage()
        hideQuickLook()
        guard let item, usesQuickLook, !item.isBrowsable else { return }
        quickLookDebouncer.schedule { [weak self] in
            self?.showQuickLook(for: item)
        }
    }

    /// Quick Look 미리보기를 닫는다. 화면에서 내려갈 때 부른다(다시 보이면 `show`가 새로 만든다).
    func close() {
        quickLookDebouncer.cancel()
        request = nil
        // `close()`는 활성화되지 않은 보기에서 Quick Look이 멈추게(assert) 한다. 항목을 비우고 떼기만 한다
        // (`shouldCloseWithWindow`라 창이 닫힐 때 정리된다).
        quickLookView?.previewItem = nil
        quickLookView?.removeFromSuperview()
        quickLookView = nil
        // 다시 보일 때 같은 항목이어도 처음부터 그리도록 지운다.
        item = nil
        imageView.image = nil
    }

    override func layout() {
        super.layout()
        imageView.frame = bounds.insetBy(dx: 16, dy: 12)
        quickLookView?.frame = bounds
        if item != nil, bucket(for: imageView.frame.size) != shownBucket {
            loadImage()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.content.setFill()
        dirtyRect.fill()
    }

    // MARK: - 내부

    private var scale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func bucket(for size: NSSize) -> Int {
        ThumbnailSizing.bucket(forPoints: Double(max(min(size.width, size.height), 64)), scale: Double(scale))
    }

    private func loadImage() {
        request = nil
        guard let item else {
            imageView.image = nil
            return
        }
        let side = max(min(imageView.frame.width, imageView.frame.height), 64)
        shownBucket = bucket(for: imageView.frame.size)
        let (image, isFinal) = thumbnails.image(for: item, pointSize: side, scale: scale, style: .preview)
        imageView.image = image
        guard !isFinal else { return }
        request = thumbnails.requestThumbnail(
            for: item, pointSize: side, scale: scale, style: .preview, priority: true
        ) { [weak self] image in
            guard let self, self.item?.url == item.url else { return }
            self.imageView.image = image
        }
    }

    private func showQuickLook(for item: FileItem) {
        guard self.item?.url == item.url, usesQuickLook else { return }
        if quickLookView == nil {
            guard let view = QLPreviewView(frame: bounds, style: .normal) else { return }
            view.autostarts = false
            view.shouldCloseWithWindow = true
            addSubview(view)
            quickLookView = view
        }
        quickLookView?.previewItem = item.url as NSURL
        quickLookView?.isHidden = false
    }

    private func hideQuickLook() {
        quickLookDebouncer.cancel()
        quickLookView?.isHidden = true
        quickLookView?.previewItem = nil
    }
}
