import AppKit
import DachsniffCore

/// 갤러리 보기. 위에 선택한 항목의 큰 미리보기와 이름·정보, 아래에 썸네일 필름 띠를 둔다.
///
/// ←/→로 항목을 옮기고, 열기·훑어보기·문맥 메뉴는 아이콘 보기와 같다. 정렬은 설정을 따르고 그룹은 쓰지 않는다.
/// 폴더를 처음 보여 줄 때 첫 항목을 고른다(Finder와 같다).
final class GalleryViewController: FileCollectionController {
    static let thumbnailSize: CGFloat = 56

    private lazy var preview = GalleryPreviewView(thumbnails: thumbnails)
    private let nameLabel = NSTextField(labelWithString: "")
    private let infoLabel = NSTextField(labelWithString: "")
    /// 큰 미리보기 아래 정보 줄 끝의 태그 점·iCloud 상태(필름 띠에는 이름이 없어 장식도 없다).
    let leadDecorations = ItemDecorationStack()
    private let formatter = FileItemFormatter()

    /// false면 큰 미리보기에 Quick Look 없이 썸네일만 쓴다.
    var usesQuickLook: Bool {
        get { preview.usesQuickLook }
        set { preview.usesQuickLook = newValue }
    }

    /// 큰 미리보기가 보여 주는 항목: 마지막으로 옮겨 간 항목, 없으면 마지막 선택 항목.
    var leadItem: FileItem? {
        let selection = collectionView.selectionIndexPaths
        if let cursor, selection.contains(cursor) { return item(at: cursor) }
        return selection.sorted().last.flatMap(item(at:))
    }

    override var itemStyle: FileIconStyle { .thumbnail(size: Self.thumbnailSize) }

    /// 한 줄뿐이라 위/아래는 제자리다.
    override var navigationColumns: Int { max(itemCount, 1) }

    override func makeSections(_ items: [FileItem]) -> [ItemSection] {
        ItemGrouper.sections(for: items, grouping: .none,
                             sortKey: viewSettings.sortKey, ascending: viewSettings.sortAscending)
    }

    // MARK: - 뷰 구성

    override func loadView() {
        configureScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = true
        // 필름 띠는 높이만 창에 맞추고 너비는 가로 배치가 정한다.
        collectionView.autoresizingMask = [.height]

        nameLabel.font = .boldSystemFont(ofSize: 13)
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingMiddle
        infoLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        infoLabel.textColor = .secondaryLabelColor
        infoLabel.alignment = .center
        infoLabel.lineBreakMode = .byTruncatingTail
        for label in [nameLabel, infoLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        let container = GalleryBackgroundView()
        let separator = NSBox()
        separator.boxType = .separator
        let views: [NSView] = [preview, nameLabel, infoLabel, leadDecorations, separator, scrollView]
        for subview in views {
            subview.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(subview)
        }
        // 항상 보이는 스크롤 막대(마우스 연결 시)가 높이를 먹어도 한 줄이 들어가게 한다.
        let scroller = NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let stripHeight = itemStyle.itemSize.height + 12 + scroller
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: container.topAnchor),
            preview.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            nameLabel.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 6),
            nameLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            infoLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            infoLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            infoLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
            leadDecorations.centerYAnchor.constraint(equalTo: infoLabel.centerYAnchor),
            leadDecorations.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            separator.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 8),
            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scrollView.heightAnchor.constraint(equalToConstant: stripHeight),
        ])
        view = container
    }

    override func makeCollectionLayout() -> NSCollectionViewLayout {
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = itemStyle.itemSize
        layout.minimumLineSpacing = 4
        layout.sectionInset = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        return layout
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updatePreview()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        preview.close()
    }

    // MARK: - 선택과 미리보기

    override func itemsDidLoad() {
        guard let first = displayOrder.first else { return }
        setSelection([first], cursor: first, scroll: true)
    }

    override func selectionDidChange() {
        updatePreview()
    }

    /// 고른 파일이 바뀌었으면 큰 미리보기와 정보 줄도 새로 그린다.
    override func itemsDidUpdate() {
        updatePreview()
    }

    /// 갤러리는 큰 미리보기 아래 이름을 그 자리에서 고친다.
    override func renameField(for file: FileItem) -> NSTextField? {
        leadItem?.url == file.url ? nameLabel : nil
    }

    override func renameFieldDidEnd() {
        updatePreview()
    }

    override func decorationsDidChange(_ keys: Set<String>) {
        guard let lead = leadItem, keys.contains(ItemListDiff.key(for: lead.url)) else { return }
        leadDecorations.apply(interactions.decorations.decoration(for: lead.url))
    }

    private func updatePreview() {
        guard isViewLoaded, !isRenaming else { return }
        let lead = leadItem
        preview.show(lead)
        let count = collectionView.selectionIndexPaths.count
        if let lead {
            nameLabel.stringValue = count > 1 ? "\(lead.name) 외 \(count - 1)개" : lead.name
            infoLabel.stringValue = info(for: lead)
            leadDecorations.apply(interactions.decorations.decoration(for: lead.url))
        } else {
            leadDecorations.apply(nil)
            nameLabel.stringValue = ""
            infoLabel.stringValue = itemCount == 0 ? "항목 없음" : ""
        }
    }

    private func info(for item: FileItem) -> String {
        var parts = [formatter.kind(item)]
        if item.size != nil { parts.append(formatter.size(item)) }
        if item.modifiedAt != nil { parts.append(formatter.modified(item)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// 갤러리 전체 배경.
private final class GalleryBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Theme.content.setFill()
        dirtyRect.fill()
    }
}
