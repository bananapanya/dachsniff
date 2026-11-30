import AppKit
import FinderPlusCore

// MARK: - 탭 끌어 놓기 받기
//
// 같은 막대 안에서 놓으면 순서를 바꾸고, 다른 칸의 막대에 놓으면 그 칸으로 옮긴다.
// 실제 변경은 창이 모델에 한다(`PaneLayout.dropTab`). 여기서는 놓을 위치만 계산해 알린다.
// 탭이 아니라 파일을 끌어오면 `+FileDrop.swift`가 받는다.

extension TabBarView {
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDrop(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDrop(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropIndicator.isHidden = true
        endFileDrop()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        dropIndicator.isHidden = true
        endFileDrop()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropIndicator.isHidden = true
        guard let tabID = draggedTabID(sender) else { return performFileDrop(sender) }
        onDropTab?(tabID, insertionIndex(sender))
        return true
    }

    // MARK: - 도움 함수

    private func updateDrop(_ info: NSDraggingInfo) -> NSDragOperation {
        guard draggedTabID(info) != nil else {
            dropIndicator.isHidden = true
            return updateFileDrop(info)
        }
        showIndicator(at: insertionIndex(info))
        return .move
    }

    /// 이 창의 탭을 끌고 있으면 그 id.
    private func draggedTabID(_ info: NSDraggingInfo) -> UUID? {
        guard info.draggingSource is TabItemView,
              let value = info.draggingPasteboard.string(forType: TabItemView.dragType),
              let id = UUID(uuidString: value),
              canAcceptTab?(id) ?? false
        else { return nil }
        return id
    }

    private func insertionIndex(_ info: NSDraggingInfo) -> Int {
        let point = convert(info.draggingLocation, from: nil)
        return PaneGeometry.insertionIndex(at: Double(point.x), tabMidpoints: itemViews.map { Double($0.frame.midX) })
    }

    private func showIndicator(at index: Int) {
        let x: CGFloat
        if itemViews.isEmpty {
            x = 0
        } else if index < itemViews.count {
            x = itemViews[index].frame.minX
        } else {
            x = itemViews[itemViews.count - 1].frame.maxX
        }
        dropIndicator.frame = NSRect(x: max(x - 1, 0), y: 3, width: 2, height: bounds.height - 6)
        dropIndicator.isHidden = false
    }
}
