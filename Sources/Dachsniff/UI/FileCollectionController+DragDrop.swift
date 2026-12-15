import AppKit
import DachsniffCore

/// 아이콘·갤러리 보기의 끌어 놓기를 칸의 `FileItemInteractions`로 잇는다(목록·컬럼과 같은 규칙).
///
/// - 끌기: 항목을 파일 URL로 내보낸다. 이름을 고치는 동안은 끌지 않는다.
/// - 놓기: 폴더 칸 위면 그 폴더, 빈 곳·파일 칸 위면 지금 폴더(`interactions.folderURL`, 검색 결과면 받지 않음).
final class CollectionDragDropHandler: NSObject, NSCollectionViewDelegate {
    private weak var controller: FileCollectionController?

    init(controller: FileCollectionController) {
        self.controller = controller
    }

    private var interactions: FileItemInteractions? { controller?.interactions }

    /// 끌기 형식과 끌기 동작을 등록한다.
    func register() {
        guard let collectionView = controller?.collectionView else { return }
        collectionView.registerForDraggedTypes([.fileURL])
        collectionView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: false)
        collectionView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: true)
    }

    // MARK: - 끌기

    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
        !(interactions?.isRenaming ?? true)
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        guard let item = controller?.item(at: indexPath) else { return nil }
        return interactions?.pasteboardWriter(for: item)
    }

    func collectionView(
        _ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint, forItemsAt indexPaths: Set<IndexPath>
    ) {
        interactions?.draggingBegan()
    }

    func collectionView(
        _ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
        endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation
    ) {
        interactions?.draggingEnded(session, operation: operation)
    }

    // MARK: - 놓기

    func collectionView(
        _ collectionView: NSCollectionView, validateDrop draggingInfo: NSDraggingInfo,
        proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
        dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
    ) -> NSDragOperation {
        let item = proposedDropOperation.pointee == .on ? controller?.item(at: proposedDropIndexPath.pointee as IndexPath) : nil
        guard let interactions,
              let target = interactions.dropTarget(draggingInfo, item: item, background: interactions.folderURL) else {
            return []
        }
        if !target.isItem {
            // 지금 폴더에 넣는다. 파일 칸 위라도 그 칸을 강조하지 않는다.
            proposedDropOperation.pointee = .before
        }
        return target.operation
    }

    func collectionView(
        _ collectionView: NSCollectionView, acceptDrop draggingInfo: NSDraggingInfo,
        indexPath: IndexPath, dropOperation: NSCollectionView.DropOperation
    ) -> Bool {
        guard let interactions else { return false }
        let item = dropOperation == .on ? controller?.item(at: indexPath) : nil
        return interactions.acceptDrop(draggingInfo, item: item, background: interactions.folderURL)
    }
}
