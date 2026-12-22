import AppKit
import DachsniffCore

/// 문맥 메뉴를 연 항목. 메뉴가 떠 있는 동안 목록이 바뀌어도 액션이 처음 누른 항목에 가도록, 행 번호 대신 항목을 붙든다.
///
/// 메뉴 항목의 액션은 메뉴가 닫힌 뒤 같은 차례 안에서 불린다. 그래서 대상은 다음 차례에 지운다.
final class ContextMenuTarget {
    private(set) var item: FileItem?
    private var isOpen = false
    /// 메뉴를 닫자마자 다시 열면 앞 메뉴의 지우기가 새 메뉴 도중에 온다. 그것을 버리는 데 쓴다.
    private var generation = 0

    /// `menu(for:)`에서 부른다. 메뉴가 끝내 열리지 않으면 대상도 남기지 않는다.
    func begin(_ item: FileItem?) {
        self.item = item
        isOpen = false
        generation += 1
        clearLater { !$0.isOpen }
    }

    func menuWillOpen() {
        isOpen = true
    }

    func menuDidClose() {
        isOpen = false
        clearLater { _ in true }
    }

    /// 우클릭한 항목이 선택에 없으면 그 항목만, 있으면(또는 빈 곳이면) nil.
    func unselected(in selection: @autoclosure () -> [FileItem]) -> FileItem? {
        guard let item, !selection().contains(where: { $0.url.path == item.url.path }) else { return nil }
        return item
    }

    private func clearLater(if condition: @escaping (ContextMenuTarget) -> Bool) {
        let current = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == current, condition(self) else { return }
            self.item = nil
        }
    }
}

/// 문맥 메뉴의 대상을 `menuTarget`에 붙드는 표. 목록과 컬럼이 같이 쓴다.
class ContextMenuTableView: NSTableView {
    var menuTarget = ContextMenuTarget()
    var itemAtRow: ((Int) -> FileItem?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        let row = row(at: convert(event.locationInWindow, from: nil))
        let item = row < 0 ? nil : itemAtRow?(row)
        // 빈 곳의 메뉴는 그 폴더에 한다. Finder처럼 선택을 풀어 골라 둔 항목이 대상이 되지 않게 한다.
        if menu != nil, item == nil { deselectAll(nil) }
        menuTarget.begin(menu == nil ? nil : item)
        return menu
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        menuTarget.menuWillOpen()
    }

    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        super.didCloseMenu(menu, with: event)
        menuTarget.menuDidClose()
    }
}
