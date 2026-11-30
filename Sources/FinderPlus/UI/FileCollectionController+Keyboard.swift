import AppKit
import FinderPlusCore

/// 키 입력과 더블클릭: 목록 보기와 같은 규칙(Return 열기, Space 훑어보기, Delete 뒤로, Esc 검색 닫기,
/// 이름 앞부분으로 고르기).
extension FileCollectionController {
    func handle(_ command: FileListKeyCommand) -> Bool {
        switch command {
        case .open:
            let items = selectedItems
            if !items.isEmpty { onOpen?(items) }
        case .preview:
            previewService.toggle()
        case .back:
            onBack?()
        case .cancel:
            return onCancel?() ?? false
        }
        return true
    }

    func open(at indexPath: IndexPath, commandHeld: Bool) {
        guard let file = item(at: indexPath) else { return }
        if commandHeld, let onOpenInNewTab {
            onOpenInNewTab([file])
        } else {
            onOpen?([file])
        }
    }

    /// 화살표로 선택을 옮긴다. ⇧를 누르면 기존 선택에 더한다.
    func moveSelection(_ direction: GridDirection, extending: Bool) -> Bool {
        let navigator = GridNavigator(sectionCounts: sections.map(\.items.count), columns: navigationColumns)
        let current = (cursor ?? collectionView.selectionIndexPaths.sorted().last)
            .map { GridPosition(section: $0.section, item: $0.item) }
        guard let target = navigator.move(from: current, direction) else { return true }
        let path = IndexPath(item: target.item, section: target.section)
        var paths = extending ? collectionView.selectionIndexPaths : []
        paths.insert(path)
        setSelection(paths, cursor: path, scroll: true)
        return true
    }

    /// 이름 앞부분으로 항목을 고른다.
    func typeSelect(_ text: String) -> Bool {
        let query = typeSelectBuffer.append(text)
        let names = displayOrder.map { item(at: $0)?.name ?? "" }
        guard let index = TypeSelectBuffer.bestMatch(for: query, in: names) else { return true }
        let path = displayOrder[index]
        setSelection([path], cursor: path, scroll: true)
        return true
    }

    /// Quick Look이 떠 있을 때 화살표로 선택을 옮긴다.
    func forwardPreviewKey(_ event: NSEvent) -> Bool {
        let arrowKeyCodes: Set<UInt16> = [123, 124, 125, 126]
        guard arrowKeyCodes.contains(event.keyCode) else { return false }
        collectionView.keyDown(with: event)
        return true
    }
}
