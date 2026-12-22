import AppKit
import DachsniffCore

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

    /// 화살표로 선택을 옮긴다. ⇧를 누르면 기존 선택에 더하고, 온 길을 되돌아가면 더한 항목을 뺀다(목록과 같다).
    func moveSelection(_ direction: GridDirection, extending: Bool) -> Bool {
        let navigator = GridNavigator(sectionCounts: sections.map(\.items.count), columns: navigationColumns)
        let current = cursor ?? collectionView.selectionIndexPaths.sorted().last
        guard let target = navigator.move(from: current.map { GridPosition(section: $0.section, item: $0.item) }, direction) else {
            return true
        }
        let path = IndexPath(item: target.item, section: target.section)
        let paths = extending ? extendedSelection(from: current, to: path) : [path]
        setSelection(paths, cursor: path, scroll: true)
        return true
    }

    private func extendedSelection(from current: IndexPath?, to target: IndexPath) -> Set<IndexPath> {
        var paths = collectionView.selectionIndexPaths
        if let current, current != target, let from = key(at: current), let to = key(at: target) {
            // 그 사이 선택이 다른 방법으로 바뀌었으면 지금 항목에서 새로 시작한다.
            let isIntact = extensionTrail.last == from && extensionTrail.allSatisfy { indexByKey[$0].map(paths.contains) == true }
            if !isIntact { extensionTrail = [from] }
            if extensionTrail.dropLast().last == to {
                extensionTrail.removeLast()
                if !extensionTrail.contains(from) { paths.remove(current) }
            } else {
                extensionTrail.append(to)
            }
        }
        paths.insert(target)
        return paths
    }

    private func key(at path: IndexPath) -> ItemKey? {
        item(at: path).map { ItemKey($0.url) }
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
