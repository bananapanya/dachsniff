import AppKit

/// 아이콘 보기의 격자 배치. 칸 크기가 모두 같아 위치를 계산으로 바로 구한다(항목이 수만 개여도 빠르다).
///
/// 폭에 들어가는 만큼 열을 두고, 남는 폭은 열마다 고르게 나눠 칸을 열 가운데에 놓는다.
/// 구간(그룹)마다 머리글을 두고 새 줄에서 시작한다.
final class IconGridLayout: NSCollectionViewLayout {
    var itemSize = NSSize(width: 100, height: 100) {
        didSet { if itemSize != oldValue { invalidateLayout() } }
    }
    /// 구간에 머리글을 그릴지. 그룹이 없으면 false.
    var hasHeader: (Int) -> Bool = { _ in false }
    var headerHeight: CGFloat = 30
    var insets = NSEdgeInsets(top: 8, left: 10, bottom: 12, right: 10)
    var rowSpacing: CGFloat = 4
    var sectionSpacing: CGFloat = 10

    /// 지금 배치의 열 수. 위/아래 화살표 이동에 쓴다.
    private(set) var columns = 1

    private struct Section {
        let top: CGFloat
        let itemsTop: CGFloat
        let count: Int
        let rows: Int
        let showsHeader: Bool
        let bottom: CGFloat
    }

    private var sections: [Section] = []
    private var columnWidth: CGFloat = 100
    private var contentSize = NSSize.zero
    private var preparedWidth: CGFloat = -1

    private var rowPitch: CGFloat { itemSize.height + rowSpacing }

    private var availableWidth: CGFloat {
        guard let collectionView else { return 0 }
        return collectionView.enclosingScrollView?.contentView.bounds.width ?? collectionView.bounds.width
    }

    // MARK: - 계산

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let width = availableWidth
        preparedWidth = width
        let usable = max(width - insets.left - insets.right, itemSize.width)
        columns = max(1, Int(usable / itemSize.width))
        columnWidth = usable / CGFloat(columns)

        sections = []
        var y = insets.top
        for section in 0..<collectionView.numberOfSections {
            let count = collectionView.numberOfItems(inSection: section)
            let showsHeader = hasHeader(section)
            let top = y
            if showsHeader { y += headerHeight }
            let rows = (count + columns - 1) / columns
            let itemsTop = y
            y += CGFloat(rows) * rowPitch - (rows > 0 ? rowSpacing : 0)
            sections.append(Section(top: top, itemsTop: itemsTop, count: count, rows: rows, showsHeader: showsHeader, bottom: y))
            if showsHeader { y += sectionSpacing }
        }
        contentSize = NSSize(width: width, height: y + insets.bottom)
    }

    override var collectionViewContentSize: NSSize { contentSize }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        abs(availableWidth - preparedWidth) > 0.5
    }

    func frameForItem(at indexPath: IndexPath) -> NSRect? {
        guard sections.indices.contains(indexPath.section) else { return nil }
        let section = sections[indexPath.section]
        guard (0..<section.count).contains(indexPath.item) else { return nil }
        let column = indexPath.item % columns, row = indexPath.item / columns
        let x = insets.left + CGFloat(column) * columnWidth + (columnWidth - itemSize.width) / 2
        return NSRect(x: x.rounded(), y: section.itemsTop + CGFloat(row) * rowPitch,
                      width: itemSize.width, height: itemSize.height)
    }

    private func headerFrame(for section: Int) -> NSRect? {
        guard sections.indices.contains(section), sections[section].showsHeader else { return nil }
        return NSRect(x: 0, y: sections[section].top, width: contentSize.width, height: headerHeight)
    }

    // MARK: - 속성 제공

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        var result: [NSCollectionViewLayoutAttributes] = []
        for (index, section) in sections.enumerated() {
            guard section.top <= rect.maxY, section.bottom >= rect.minY else { continue }
            if let header = layoutAttributesForSupplementaryView(
                ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: index)
            ), header.frame.intersects(rect) {
                result.append(header)
            }
            guard section.rows > 0 else { continue }
            let firstRow = max(0, Int(floor((rect.minY - section.itemsTop) / rowPitch)))
            let lastRow = min(section.rows - 1, Int(floor((rect.maxY - section.itemsTop) / rowPitch)))
            guard firstRow <= lastRow else { continue }
            let firstItem = firstRow * columns
            let endItem = min(section.count, (lastRow + 1) * columns)
            for item in firstItem..<endItem {
                if let attributes = layoutAttributesForItem(at: IndexPath(item: item, section: index)) {
                    result.append(attributes)
                }
            }
        }
        return result
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard let frame = frameForItem(at: indexPath) else { return nil }
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
        attributes.frame = frame
        return attributes
    }

    override func layoutAttributesForSupplementaryView(
        ofKind elementKind: NSCollectionView.SupplementaryElementKind, at indexPath: IndexPath
    ) -> NSCollectionViewLayoutAttributes? {
        guard elementKind == NSCollectionView.elementKindSectionHeader,
              let frame = headerFrame(for: indexPath.section) else { return nil }
        let attributes = NSCollectionViewLayoutAttributes(
            forSupplementaryViewOfKind: elementKind, with: IndexPath(item: 0, section: indexPath.section)
        )
        attributes.frame = frame
        attributes.zIndex = 1
        return attributes
    }

    /// 끌어 놓기 대상: 놓는 위치의 항목(폴더에 놓기). 빈 곳이면 마지막 항목 뒤의 틈(지금 폴더에 놓기)이다.
    /// nil이면 컬렉션 뷰가 놓기를 아예 받지 않는다. 끼울 자리를 보여 주는 것이 아니므로 틈의 크기는 0이다.
    override func layoutAttributesForDropTarget(at pointInCollectionView: NSPoint) -> NSCollectionViewLayoutAttributes? {
        if let indexPath = collectionView?.indexPathForItem(at: pointInCollectionView) {
            return layoutAttributesForItem(at: indexPath)
        }
        let end = IndexPath(item: sections.last?.count ?? 0, section: max(sections.count - 1, 0))
        let gap = NSCollectionViewLayoutAttributes(forInterItemGapBefore: end)
        gap.frame = NSRect(origin: pointInCollectionView, size: .zero)
        return gap
    }
}
