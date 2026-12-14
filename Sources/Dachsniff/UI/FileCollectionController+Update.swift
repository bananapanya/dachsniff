import AppKit
import DachsniffCore

// MARK: - 항목 갱신과 선택
//
// 같은 폴더를 다시 읽으면(⌘R, 작업 뒤, 실시간 갱신) 바뀐 것이 없을 때 아무것도 하지 않고, 속성만 바뀌고 순서가 같으면
// 보이는 칸만 다시 채운다. 항목이 생기거나 사라지면 다시 배치하되 선택(URL로)과 스크롤 위치를 지킨다.
// 이름을 고치는 중이면 끝날 때까지 미룬다.

extension FileCollectionController {
    func show(_ items: [FileItem], keepingState: Bool) {
        if interactions.isRenaming {
            deferredShow = (items, keepingState || deferredShow?.keepingState == true)
            return
        }
        if let filterBar {
            allItems = items
            filterBar.refresh()
            if filterBar.matches == nil { redrawFilter() }
            return
        }
        guard keepingState else {
            allItems = items
            rebuildSections()
            collectionView.reloadData()
            typeSelectBuffer.reset()
            setSelection([], cursor: nil, scroll: false)
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            itemsDidLoad()
            return
        }
        let diff = ItemListDiff.between(allItems, items)
        guard !diff.isEmpty else { return }
        let oldOrder = self.items.map { ItemListDiff.key(for: $0.url) }
        allItems = items
        if !diff.changesMembership {
            let before = sections.map(\.id)
            rebuildSections()
            if sections.map(\.id) == before, self.items.map({ ItemListDiff.key(for: $0.url) }) == oldOrder {
                // 순서가 그대로면 보이는 칸만 다시 채운다.
                refreshVisibleItems(fully: true)
                previewService.refresh()
                return
            }
        }
        reloadKeepingState()
    }

    /// 보이는 항목만 선택하고 첫 항목이 보이게 한다. 하나라도 선택했으면 true.
    @discardableResult
    func select(_ urls: [URL]) -> Bool {
        let paths = urls.compactMap(indexPath(for:))
        guard let first = paths.first else { return false }
        setSelection(Set(paths), cursor: first, scroll: true)
        return true
    }

    /// 잘라내기 표시가 바뀌었을 때 보이는 칸의 흐림을 다시 정한다(`isDimmed`가 `interactions`에 묻는다).
    func refreshCutState() {
        refreshVisibleItems(fully: false)
    }

    /// 장식이 바뀐 항목의 보이는 칸만 고친다(칸을 다시 만들거나 배치하지 않는다).
    func refreshDecorations(_ keys: Set<String>) {
        let style = itemStyle, scale = backingScale
        for visible in collectionView.visibleItems() {
            guard let cell = visible as? FileIconItem, let file = cell.file,
                  keys.contains(ItemListDiff.key(for: file.url)) else { continue }
            // 늦게 읽힌 아이콘으로 바꾼다. 썸네일이 이미 있으면 썸네일이 그대로 나온다.
            cell.setImage(thumbnails.image(for: file, pointSize: style.iconSize, scale: scale).image)
            // 이름을 그리지 않는 칸(갤러리의 필름 띠)에는 장식을 붙이지 않는다.
            if style.labelLines > 0 { cell.setDecoration(interactions.decorations.decoration(for: file.url)) }
        }
        decorationsDidChange(keys)
    }

    // MARK: - 구간

    func rebuildSections() {
        let displayed = filterBar?.matches ?? allItems
        sections = filterBar?.orderedSections ?? makeSections(displayed)
        indexByPath = [:]
        indexByPath.reserveCapacity(displayed.count)
        displayOrder = []
        displayOrder.reserveCapacity(displayed.count)
        for (sectionIndex, section) in sections.enumerated() {
            for (itemIndex, item) in section.items.enumerated() {
                let path = IndexPath(item: itemIndex, section: sectionIndex)
                indexByPath[Self.pathKey(item.url)] = path
                displayOrder.append(path)
            }
        }
    }

    func regroupKeepingSelection() {
        let selectedURLs = selectedItems.map(\.url)
        let cursorURL = cursor.flatMap(item(at:))?.url
        rebuildSections()
        collectionView.reloadData()
        let paths = Set(selectedURLs.compactMap(indexPath(for:)))
        setSelection(paths, cursor: cursorURL.flatMap(indexPath(for:)), scroll: true)
    }

    /// 다시 배치하되 선택·기준 항목(URL로)과 스크롤 위치를 지킨다. 선택이 줄었을 때만 알린다.
    func reloadKeepingState() {
        let selectedURLs = selectedItems.map(\.url)
        let cursorURL = cursor.flatMap(item(at:))?.url
        let origin = scrollView.contentView.bounds.origin
        rebuildSections()
        collectionView.reloadData()
        let paths = Set(selectedURLs.compactMap(indexPath(for:)))
        collectionView.selectionIndexPaths = paths
        cursor = cursorURL.flatMap(indexPath(for:))
        collectionView.layoutSubtreeIfNeeded()
        let clip = scrollView.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        if paths.count != selectedURLs.count {
            selectionChanged()
        } else {
            previewService.refresh()
        }
    }
}
