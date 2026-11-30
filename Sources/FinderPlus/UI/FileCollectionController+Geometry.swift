import AppKit
import FinderPlusCore

/// 위치·영역 조회(끌어 놓기, 이름 바꾸기 편집 필드, 스크롤). 좌표는 모두 `collectionView` 좌표다.
extension FileCollectionController {
    /// 배치로 찾는다(칸이 만들어져 있지 않아도 된다).
    func item(at point: NSPoint) -> FileItem? {
        let probe = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        let hit = collectionView.collectionViewLayout?.layoutAttributesForElements(in: probe).first {
            $0.representedElementCategory == .item && $0.frame.contains(point)
        }
        return hit?.indexPath.flatMap(item(at:))
    }

    func itemFrame(for url: URL) -> NSRect? {
        guard let path = indexPath(for: url) else { return nil }
        collectionView.layoutSubtreeIfNeeded()
        return collectionView.layoutAttributesForItem(at: path)?.frame
    }

    /// 칸이 화면에 없어도 배치와 이름 폭으로 계산한다. 이름을 그리지 않는 화면(갤러리 필름 띠)은 nil.
    func labelFrame(for url: URL) -> NSRect? {
        guard let path = indexPath(for: url), let file = item(at: path), let frame = itemFrame(for: url) else { return nil }
        let style = itemStyle
        guard style.labelLines > 0 else { return nil }
        let lines = NameLineBreaker.lines(for: file.name, font: style.font, width: style.labelTextWidth, maxLines: style.labelLines)
        let widths = lines.map { NameLineBreaker.width(of: $0, font: style.font) }
        let local = style.labelFrame(in: NSRect(origin: .zero, size: frame.size), lineWidths: widths)
        return local.offsetBy(dx: frame.minX, dy: frame.minY)
    }

    func scrollToVisible(_ path: IndexPath) {
        collectionView.layoutSubtreeIfNeeded()
        guard let frame = collectionView.layoutAttributesForItem(at: path)?.frame else { return }
        collectionView.scrollToVisible(frame.insetBy(dx: -4, dy: -6))
    }
}
