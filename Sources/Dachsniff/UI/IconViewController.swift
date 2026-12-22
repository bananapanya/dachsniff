import AppKit
import DachsniffCore

/// 아이콘 보기. 썸네일(없으면 아이콘)과 그 아래 두 줄 이름을 격자로 늘어놓는다.
///
/// 정렬·그룹·아이콘 크기·글자 크기는 `apply(_:)`로 받는다. 그룹이 있으면 구간마다 머리글을 둔다.
/// 트랙패드로 확대/축소하면 아이콘 크기를 바꾸고, 제스처가 끝날 때 `onViewSettingsChange`로 알린다.
final class IconViewController: FileCollectionController {
    private let gridLayout = IconGridLayout()
    /// 확대 제스처가 시작될 때의 아이콘 크기. 제스처 동안의 배율을 여기에 곱한다.
    private var pinchStartSize: Double?
    private var pinchScale: Double = 1

    override var navigationColumns: Int { gridLayout.columns }

    override func makeCollectionLayout() -> NSCollectionViewLayout { gridLayout }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.register(
            FileSectionHeaderView.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: FileSectionHeaderView.reuseID
        )
        // 항목 사이에 놓을 때 컬렉션 뷰가 요구하는 뷰. 자리는 정렬이 정하므로 아무것도 그리지 않는다.
        collectionView.register(
            NSView.self, forSupplementaryViewOfKind: NSCollectionView.elementKindInterItemGapIndicator,
            withIdentifier: FileSectionHeaderView.reuseID
        )
        gridLayout.hasHeader = { [weak self] section in
            guard let self, self.viewSettings.grouping != .none, self.sections.indices.contains(section) else { return false }
            return !self.sections[section].title.isEmpty
        }
        updateLayoutMetrics()
        collectionView.onMagnify = { [weak self] event in
            self?.handleMagnify(event)
        }
    }

    override func viewSettingsDidChange(from old: ViewSettings) {
        guard isViewLoaded else { return }
        let sizeChanged = old.iconSize != viewSettings.iconSize || old.textSize != viewSettings.textSize
        if sizeChanged {
            keepingPlace {
                updateLayoutMetrics()
                refreshVisibleItems(fully: true)
            }
        } else if old.grouping != viewSettings.grouping {
            gridLayout.invalidateLayout()
        }
    }

    /// 칸 크기를 바꿔도 보던 곳을 지킨다. 가운데 항목은 같은 높이에 두고, 보이던 선택 항목은 계속 보이게 한다.
    /// 맨 위를 보고 있었으면 맨 위에 둔다.
    private func keepingPlace(_ resize: () -> Void) {
        collectionView.layoutSubtreeIfNeeded()
        let clip = scrollView.contentView
        let before = clip.bounds
        func distance(_ frame: NSRect) -> CGFloat { hypot(frame.midX - before.midX, frame.midY - before.midY) }
        let center = gridLayout.layoutAttributesForElements(in: before)
            .filter { $0.representedElementCategory == .item }
            .min { distance($0.frame) < distance($1.frame) }
        let showsCursor = cursor.flatMap(gridLayout.frameForItem(at:)).map { before.intersects($0) } ?? false
        resize()
        collectionView.layoutSubtreeIfNeeded()
        if before.minY > 0, let center, let frame = center.indexPath.flatMap(gridLayout.frameForItem(at:)) {
            let moved = before.offsetBy(dx: 0, dy: frame.midY - center.frame.midY)
            clip.scroll(to: clip.constrainBoundsRect(moved).origin)
            scrollView.reflectScrolledClipView(clip)
        }
        if showsCursor, let cursor { scrollToVisible(cursor) }
    }

    private func updateLayoutMetrics() {
        let style = itemStyle
        gridLayout.itemSize = style.itemSize
        // 아이콘이 작으면 줄 간격도 좁힌다.
        gridLayout.rowSpacing = style.iconSize < 48 ? 2 : 6
        gridLayout.invalidateLayout()
    }

    // MARK: - 확대/축소 제스처

    private func handleMagnify(_ event: NSEvent) {
        switch event.phase {
        case .began:
            pinchStartSize = viewSettings.iconSize
            pinchScale = 1
        case .ended, .cancelled:
            finishPinch()
            return
        default:
            break
        }
        let start = pinchStartSize ?? viewSettings.iconSize
        pinchStartSize = start
        pinchScale *= 1 + Double(event.magnification)
        var settings = viewSettings
        settings.iconSize = Self.snapped(start * pinchScale)
        applyFromUser(settings, finished: event.phase.isEmpty)
    }

    private func finishPinch() {
        guard pinchStartSize != nil else { return }
        pinchStartSize = nil
        applyFromUser(viewSettings, finished: true)
    }

    /// 크기를 4포인트 단위로 맞춘다(Finder의 슬라이더와 비슷한 단계, 다시 그리기 횟수도 줄인다).
    private static func snapped(_ size: Double) -> Double {
        let range = ViewSettings.iconSizeRange
        return min(max((size / 4).rounded() * 4, range.lowerBound), range.upperBound)
    }
}
