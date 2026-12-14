import AppKit
import DachsniffCore

// MARK: - 메뉴·장식 적기
//
// 메뉴 한 줄: "제목" 또는 "제목(꺼짐)", 하위 메뉴는 "제목 ▸ [하위1, 하위2, …]", 태그 점 줄은 "태그 점 [빨간색✓, 주황색, …]".
// 다음으로 열기의 앱 목록은 이 Mac에 설치된 앱에 따라 달라 처음 몇 개와 개수만 적는다.

extension DebugSystemScenario {
    /// 문맥 메뉴를 실제 메뉴처럼 채우고 검사해 적는다. 태그 점의 체크 상태를 읽을 때까지 잠깐 기다린다.
    func logContextMenu(_ label: String, then: @escaping () -> Void) {
        let browser = self.browser
        MainActor.assumeIsolated { browser.contextMenuController.rebuild() }
        let menu = browser.makeContextMenu()
        wait("태그 점 상태", timeout: 2, until: { Self.tagRow(in: menu)?.selection.tagsPerItem.isEmpty == false || Self.tagRow(in: menu) == nil }) {
            menu.update()
            DebugSnapshot.log("  문맥 메뉴(\(label)): \(Self.describe(menu))")
            then()
        }
    }

    /// 메뉴 항목들을 한 줄로. 구분선은 "|".
    static func describe(_ menu: NSMenu, validate: ((NSMenuItem) -> Bool)? = nil) -> String {
        var parts: [String] = []
        for item in menu.items {
            if item.isSeparatorItem {
                if parts.last != "|" { parts.append("|") }
                continue
            }
            if item.isHidden { continue }
            parts.append(describe(item, enabled: validate?(item) ?? item.isEnabled))
        }
        while parts.last == "|" { parts.removeLast() }
        return parts.joined(separator: ", ")
    }

    static func describe(_ item: NSMenuItem, enabled: Bool) -> String {
        if let row = item.view as? TagColorRowView {
            let dots = StandardTags.all.map { tag -> String in
                switch row.selection.state(of: tag) {
                case .all: return tag.name + "✓"
                case .mixed: return tag.name + "−"
                case .none: return tag.name
                }
            }
            return "태그 점 [\(dots.joined(separator: " "))]"
        }
        var text = item.title
        if !item.keyEquivalent.isEmpty { text += "(\(shortcut(item)))" }
        if item.isAlternate { text = "⌃대체: " + text }
        if !enabled { text += "(꺼짐)" }
        if let submenu = item.submenu {
            MainActor.assumeIsolated {
                (submenu as? OpenWithMenu)?.populate()
                (submenu as? ShareSubmenu)?.populate()
            }
            var titles = submenu.items.filter { !$0.isSeparatorItem }.map { $0.title + ($0.isEnabled ? "" : "(꺼짐)") }
            if submenu is OpenWithMenu, titles.count > 4 {
                titles = Array(titles.prefix(3)) + ["… 모두 \(titles.count)개, 마지막 \(titles.last ?? "")"]
            }
            text += " ▸ [\(titles.joined(separator: ", "))]"
        }
        return text
    }

    /// 단축키 표기: ⌃⌥⇧⌘ + 키.
    static func shortcut(_ item: NSMenuItem) -> String {
        let flags = item.keyEquivalentModifierMask
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        let names: [String: String] = [
            MainMenuBuilder.Key.up: "↑", MainMenuBuilder.Key.down: "↓", MainMenuBuilder.Key.backspace: "⌫", MainMenuBuilder.Key.f2: "F2",
        ]
        return text + (names[item.keyEquivalent] ?? item.keyEquivalent.uppercased())
    }

    static func tagRow(in menu: NSMenu) -> TagColorRowView? {
        menu.items.lazy.compactMap { $0.view as? TagColorRowView }.first
    }

    /// 메인 메뉴의 항목을 앱이 하듯 응답자에게 물어 켜짐을 정한다(탐색 화면 → 창 → 앱 delegate 순).
    func validateLikeApp(_ item: NSMenuItem) -> Bool {
        if item.submenu != nil { return item.isEnabled }
        guard let action = item.action else { return false }
        // 대상이 정해진 항목(하위 메뉴, 태그…)은 그 대상에, 아니면 응답자 체인 순서대로 묻는다.
        let candidates: [AnyObject?] = item.target != nil ? [item.target] : [browser, controller, controller.window, NSApp.delegate, NSApp]
        for case let target? in candidates where target.responds(to: action) {
            return (target as? NSMenuItemValidation)?.validateMenuItem(item) ?? true
        }
        return false
    }

    /// 메인 메뉴의 한 메뉴(이름으로)를 채우고 적는다.
    func logMainMenu(_ title: String) {
        guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == title }) else {
            DebugSnapshot.log("  \(title) 메뉴: 없음")
            return
        }
        MainActor.assumeIsolated {
            if let delegate = menu.delegate as? FileMenuController {
                delegate.browserProvider = { [weak self] in self?.browser }
                delegate.menuNeedsUpdate(menu)
            }
        }
        DebugSnapshot.log("  \(title) 메뉴: \(Self.describe(menu, validate: validateLikeApp))")
    }

    // MARK: - 장식

    /// 지금 화면의 항목마다 그려진 장식(태그 점, iCloud 상태). 장식이 없는 항목은 적지 않는다.
    func decorationSummary() -> String {
        let view = browser.activeView
        var parts: [String] = []
        for item in view.items {
            let summary = decorationSummary(for: item.url, in: view)
            if !summary.isEmpty { parts.append("\(item.name): \(summary)") }
        }
        return parts.isEmpty ? "없음" : parts.joined(separator: "; ")
    }

    func decorationSummary(for url: URL, in view: PaneContentView) -> String {
        if let list = view as? FileListViewController, let row = list.row(of: url) {
            return (list.nameCell(atRow: row) as? FileNameCellView)?.decorationStack.summary ?? "?"
        }
        if let collection = view as? FileCollectionController, collection.indexPath(for: url) != nil {
            if let gallery = view as? GalleryViewController {
                return gallery.leadItem.map { ItemListDiff.key(for: $0.url) } == ItemListDiff.key(for: url) ? gallery.leadDecorations.summary : ""
            }
            collection.collectionView.layoutSubtreeIfNeeded()
            let key = ItemListDiff.key(for: url)
            let cell = collection.collectionView.visibleItems().compactMap { $0 as? FileIconItem }
                .first { $0.file.map { ItemListDiff.key(for: $0.url) } == key }
            return cell?.decorationSummary ?? Self.notVisible
        }
        if let columns = view as? ColumnViewController {
            return (columns.cellView(for: url) as? ColumnCellView)?.decorationStack.summary ?? Self.notVisible
        }
        return "?"
    }

    static let notVisible = "(안 보임)"

    /// 장식이 그려질 때까지 기다린 뒤 적는다.
    func logDecorations(_ label: String, expecting name: String, then: @escaping () -> Void) {
        wait("장식 \(name)", until: {
            let summary = self.decorationSummary(for: self.url(name), in: self.browser.activeView)
            return !summary.isEmpty && summary != Self.notVisible
        }) {
            DebugSnapshot.log("  장식(\(label)): \(self.decorationSummary())")
            then()
        }
    }
}
