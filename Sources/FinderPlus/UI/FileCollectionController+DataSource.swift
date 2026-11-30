import AppKit
import FinderPlusCore

// MARK: - NSCollectionViewDataSource

extension FileCollectionController: NSCollectionViewDataSource {
    func numberOfSections(in collectionView: NSCollectionView) -> Int {
        sections.count
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        sections.indices.contains(section) ? sections[section].items.count : 0
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let made = collectionView.makeItem(withIdentifier: FileIconItem.identifier, for: indexPath)
        if let cell = made as? FileIconItem, let file = item(at: indexPath) {
            configure(cell, with: file)
        }
        return made
    }

    func collectionView(
        _ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at indexPath: IndexPath
    ) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: IconSectionHeaderView.identifier, for: indexPath)
        if let header = view as? IconSectionHeaderView, sections.indices.contains(indexPath.section) {
            let section = sections[indexPath.section]
            header.configure(title: section.title, count: section.items.count)
        }
        return view
    }
}

// MARK: - NSCollectionViewDelegate

extension FileCollectionController: NSCollectionViewDelegate {
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        if indexPaths.count == 1 { cursor = indexPaths.first }
        selectionChanged()
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        if let cursor, indexPaths.contains(cursor) {
            self.cursor = collectionView.selectionIndexPaths.sorted().last
        }
        selectionChanged()
    }

    func collectionView(
        _ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem,
        forRepresentedObjectAt indexPath: IndexPath
    ) {
        // 화면 밖으로 나간 칸의 썸네일 생성은 멈춘다.
        (item as? FileIconItem)?.thumbnailRequest = nil
    }

    // MARK: 끌어 놓기 — `dragDropDelegate`에 넘긴다

    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
        dragDropDelegate?.collectionView?(collectionView, canDragItemsAt: indexPaths, with: event) ?? false
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        dragDropDelegate?.collectionView?(collectionView, pasteboardWriterForItemAt: indexPath) ?? nil
    }

    func collectionView(
        _ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint, forItemsAt indexPaths: Set<IndexPath>
    ) {
        dragDropDelegate?.collectionView?(collectionView, draggingSession: session, willBeginAt: screenPoint, forItemsAt: indexPaths)
    }

    func collectionView(
        _ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
        endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation
    ) {
        dragDropDelegate?.collectionView?(collectionView, draggingSession: session, endedAt: screenPoint, dragOperation: operation)
    }

    func collectionView(_ collectionView: NSCollectionView, updateDraggingItemsForDrag draggingInfo: NSDraggingInfo) {
        dragDropDelegate?.collectionView?(collectionView, updateDraggingItemsForDrag: draggingInfo)
    }

    func collectionView(
        _ collectionView: NSCollectionView, validateDrop draggingInfo: NSDraggingInfo,
        proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
        dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
    ) -> NSDragOperation {
        dragDropDelegate?.collectionView?(
            collectionView, validateDrop: draggingInfo,
            proposedIndexPath: proposedDropIndexPath, dropOperation: proposedDropOperation
        ) ?? []
    }

    func collectionView(
        _ collectionView: NSCollectionView, acceptDrop draggingInfo: NSDraggingInfo,
        indexPath: IndexPath, dropOperation: NSCollectionView.DropOperation
    ) -> Bool {
        dragDropDelegate?.collectionView?(collectionView, acceptDrop: draggingInfo, indexPath: indexPath, dropOperation: dropOperation) ?? false
    }
}
