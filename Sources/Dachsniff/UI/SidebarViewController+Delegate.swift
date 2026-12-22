import AppKit
import DachsniffCore

// MARK: - NSOutlineViewDelegate

extension SidebarViewController: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        if item.isGroup {
            let cell = outlineView.makeView(withIdentifier: SidebarCellFactory.headerIdentifier, owner: self) as? SidebarHeaderCell
                ?? SidebarCellFactory.makeHeaderCell()
            cell.heading.stringValue = item.title
            return cell
        }
        let cell = item.ejectableVolume != nil ? dequeueEjectableCell() : dequeueItemCell()
        cell.textField?.stringValue = item.title
        cell.showIcon(for: item)
        cell.alphaValue = item.isMissing ? 0.45 : 1
        cell.toolTip = item.toolTip
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        guard let item = item as? SidebarItem, !item.isGroup else { return nil }
        return SidebarRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? SidebarItem)?.isGroup ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        !((item as? SidebarItem)?.isGroup ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
        false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
        false
    }

    /// 파일 목록과 같다(자모로 들어온 한글도 찾는다).
    func outlineView(_ outlineView: NSOutlineView, nextTypeSelectMatchFromItem startItem: Any, toItem endItem: Any,
                     for searchString: String) -> Any? {
        TypeSelectBuffer.nextMatch(
            for: searchString, from: outlineView.row(forItem: startItem), to: outlineView.row(forItem: endItem),
            count: outlineView.numberOfRows, name: { [self] row in item(atRow: row).flatMap { $0.isGroup ? nil : $0.title } }
        ).flatMap(item(atRow:))
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        // 마우스로 바뀐 선택은 `rowClicked`에서 알린다. 여기서는 키보드 이동만 알린다.
        if let event = NSApp.currentEvent, Self.mouseEvents.contains(event.type) { return }
        // 휴지통·최근 항목은 시트를 띄우고 태그는 검색을 시작한다. 지나가기만 해도 열리면 그 아래 행으로 갈 수 없어서 Return으로 연다.
        guard let item = item(atRow: outlineView.selectedRow), item.url != nil else { return }
        open(item)
    }

    private static let mouseEvents: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]

    private func dequeueEjectableCell() -> SidebarEjectableCell {
        let cell = outlineView.makeView(withIdentifier: SidebarCellFactory.ejectableIdentifier, owner: self) as? SidebarEjectableCell
            ?? SidebarCellFactory.makeEjectableCell()
        cell.ejectButton.target = self
        cell.ejectButton.action = #selector(ejectButtonClicked(_:))
        return cell
    }

    private func dequeueItemCell() -> SidebarItemCell {
        outlineView.makeView(withIdentifier: SidebarCellFactory.itemIdentifier, owner: self) as? SidebarItemCell
            ?? SidebarCellFactory.makeItemCell()
    }
}

/// 사이드바 표. Return과 Space로 고른 행을 연다.
final class SidebarOutlineView: NSOutlineView {
    var onOpenSelection: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch FileListKeyCommand(event: event) {
        case .open, .preview: onOpenSelection?()
        default: super.keyDown(with: event)
        }
    }
}
