import AppKit
import DachsniffCore

extension BrowserWindowController {
    /// 고른 두 폴더나 두 패널의 폴더를 비교하는 창을 연다. 어느 것을 비교할지 분명하지 않으면 묻는다.
    @objc func compareFolders(_ sender: Any?) {
        if let folders = foldersToCompare {
            onCompareFolders?(folders)
            return
        }
        guard let anchor = activeBrowser?.toolbar.view else { return }
        comparablePanesMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.isFlipped ? anchor.bounds.maxY : 0), in: anchor)
    }

    /// 활성 패널과 비교할 패널을 고르는 메뉴. 화면에서 앞에 있는 패널을 왼쪽에 둔다.
    var comparablePanesMenu: NSMenu {
        let menu = NSMenu(), panes = layout.panes
        guard let active = panes.firstIndex(where: { $0.id == layout.activePaneID }) else { return menu }
        for index in panes.indices where index != active {
            let item = NSMenuItem(
                title: "비교 · 패널 \(index + 1) · \(panes[index].selectedTab.url.path)", action: nil, keyEquivalent: "")
            let folders = BothSides<URL?>(
                left: panes[min(index, active)].selectedTab.url, right: panes[max(index, active)].selectedTab.url)
            MenuItemClosureTarget.attach(to: item) { [weak self] in self?.onCompareFolders?(folders) }
            menu.addItem(item)
        }
        return menu
    }

    /// 비교할 폴더. 폴더 둘을 골랐으면 그 둘, 패널이 둘이면 패널에서 보는 폴더들이다.
    /// 패널이 하나면 고른 폴더(없으면 지금 폴더)만 정하고 나머지는 창에서 고르게 비워 둔다. 패널이 셋 이상이면 nil.
    var foldersToCompare: BothSides<URL?>? {
        let selected = selectedFolders
        if selected.count == 2 { return BothSides(left: selected[0], right: selected[1]) }
        let shown = layout.panes.map(\.selectedTab.url)
        switch shown.count {
        case 1: return BothSides(left: selected.first ?? shown[0], right: nil)
        case 2: return BothSides(left: shown[0], right: shown[0].path == shown[1].path ? nil : shown[1])
        default: return nil
        }
    }

    /// 고른 항목이 하나나 둘이고 모두 폴더면 그 폴더들.
    var selectedFolders: [URL] {
        guard let view = activeBrowser?.activeView, (1...2).contains(view.actionItemCount) else { return [] }
        let items = view.actionItems
        return items.allSatisfy(\.isBrowsable) ? items.map(\.url) : []
    }
}
