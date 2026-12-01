import AppKit

/// 갤러리 아래의 필름 띠: 한 줄로 가로로 늘어놓고 세로 가운데에 둔다. 구간은 하나만 쓴다.
/// 위치를 계산으로 바로 구해 항목이 많아도 빠르다.
final class FilmstripLayout: NSCollectionViewLayout {
    var itemSize = NSSize(width: 64, height: 64) {
        didSet { if itemSize != oldValue { invalidateLayout() } }
    }
    var spacing: CGFloat = 4
    var horizontalInset: CGFloat = 10

    private var count = 0
    private var height: CGFloat = 0

    private var pitch: CGFloat { itemSize.width + spacing }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        count = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        height = collectionView.enclosingScrollView?.contentView.bounds.height ?? collectionView.bounds.height
    }

    override var collectionViewContentSize: NSSize {
        let width = horizontalInset * 2 + CGFloat(count) * pitch - (count > 0 ? spacing : 0)
        return NSSize(width: width, height: height)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        let current = collectionView?.enclosingScrollView?.contentView.bounds.height ?? newBounds.height
        return abs(current - height) > 0.5
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        guard count > 0 else { return [] }
        let first = max(0, Int(floor((rect.minX - horizontalInset) / pitch)))
        let last = min(count - 1, Int(floor((rect.maxX - horizontalInset) / pitch)))
        guard first <= last else { return [] }
        return (first...last).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard indexPath.section == 0, (0..<count).contains(indexPath.item) else { return nil }
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: indexPath)
        attributes.frame = NSRect(x: horizontalInset + CGFloat(indexPath.item) * pitch,
                                  y: max(0, ((height - itemSize.height) / 2).rounded()),
                                  width: itemSize.width, height: itemSize.height)
        return attributes
    }

    override func layoutAttributesForDropTarget(at pointInCollectionView: NSPoint) -> NSCollectionViewLayoutAttributes? {
        guard let indexPath = collectionView?.indexPathForItem(at: pointInCollectionView) else { return nil }
        return layoutAttributesForItem(at: indexPath)
    }
}
