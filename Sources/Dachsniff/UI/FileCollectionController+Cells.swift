import AppKit
import DachsniffCore

// MARK: - 칸 구성

extension FileCollectionController {
    func isDimmed(_ file: FileItem) -> Bool {
        file.isHidden || cutPaths.contains(Self.pathKey(file.url)) || interactions.isCut(file.url)
    }

    var backingScale: CGFloat {
        view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// 칸에 항목을 채운다. 캐시에 있는 이미지(없으면 아이콘)를 바로 넣고, 필요하면 썸네일을 요청한다.
    func configure(_ cell: FileIconItem, with file: FileItem) {
        let style = itemStyle, scale = backingScale
        let (image, isFinal) = thumbnails.image(for: file, pointSize: style.iconSize, scale: scale)
        cell.configure(file, style: style, image: image, isDimmed: isDimmed(file), isEmphasized: collectionView.isEmphasized)
        cell.setMenuTarget(collectionView.menuTarget.item?.url == file.url)
        cell.setLocation(showsItemLocations ? file.url.deletingLastPathComponent().path : nil)
        // 이름을 그리지 않는 칸(갤러리의 필름 띠)에는 장식을 붙이지 않는다.
        cell.setDecoration(style.labelLines > 0 ? interactions.decorations.decoration(for: file.url) : nil)
        guard !isFinal else {
            cell.thumbnailRequest = nil
            return
        }
        cell.thumbnailRequest = thumbnails.requestThumbnail(for: file, pointSize: style.iconSize, scale: scale) { [weak cell] image in
            guard let cell, cell.file?.url == file.url else { return }
            cell.setImage(image)
        }
    }

    /// 보이는 칸을 다시 그린다. `fully`면 크기·이미지까지, 아니면 흐림·강조만.
    func refreshVisibleItems(fully: Bool) {
        let emphasized = collectionView.isEmphasized
        for visible in collectionView.visibleItems() {
            guard let cell = visible as? FileIconItem, let path = collectionView.indexPath(for: visible),
                  let file = item(at: path) else { continue }
            if fully {
                configure(cell, with: file)
            } else {
                cell.setDimmed(isDimmed(file))
                cell.setEmphasized(emphasized)
            }
        }
    }
}
