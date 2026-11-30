import AppKit
import FinderPlusCore

// MARK: - 화면 상태 적기
//
// 한 줄 형식: "화면: 아이콘 (설정 아이콘, 폴더 사진, 기억함) [*바다.png, 산.png~, …]".
// 선택은 *, 잘라낸 항목은 ~, 그룹 머리글은 [제목]. 컬럼 보기는 컬럼 줄과 가장 깊은 컬럼의 항목을 적는다.

extension DebugViewScenario {
    func logView(_ label: String = "화면") {
        let browser = self.browser
        let view = browser.activeView
        let settings = browser.viewSettings
        let remembered = browser.folderSettings.hasSettings(for: browser.settingsFolder) ? "기억함" : "기본"
        let header = "\(browser.content.mode.title) (설정 \(settings.mode.title), 폴더 \(Self.relative(browser.settingsFolder)), \(remembered))"
        DebugSnapshot.log("  \(label): \(header) \(describeItems(of: view))")
        if let columns = view as? ColumnViewController {
            let chain = columns.columnDirectories.map(Self.relative).joined(separator: " > ")
            DebugSnapshot.log("  컬럼: \(chain), 미리보기 컬럼 \(columns.previewColumn.map { $0.item.name } ?? "없음")")
        }
        DebugSnapshot.log("  현재 폴더: \(Self.relative(browser.currentURL)), 상태 줄: \(browser.statusLabel.stringValue)")
    }

    func describeItems(of view: PaneContentView) -> String {
        let selected = Set(view.selectedItems.map { ItemListDiff.key(for: $0.url) })
        func name(_ item: FileItem) -> String {
            var text = item.name
            if selected.contains(ItemListDiff.key(for: item.url)) { text = "*" + text }
            if browser.interactions.isCut(item.url) { text += "~" }
            return text
        }
        if let list = view as? FileListViewController {
            let rows = list.rows.rows.map { row -> String in
                switch row {
                case .header(let section): return "[\(section.title)]"
                case .item(let item): return name(item)
                }
            }
            return "[\(rows.joined(separator: ", "))]"
        }
        if let collection = view as? FileCollectionController, collection.sections.count > 1 {
            let parts = collection.sections.map { section in
                "[\(section.title)] " + section.items.map(name).joined(separator: ", ")
            }
            return "[\(parts.joined(separator: ", "))]"
        }
        return "[\(view.items.map(name).joined(separator: ", "))]"
    }

    /// 화면의 항목과 디스크의 실제 항목(숨김 제외)을 적는다.
    func logListing(_ label: String = "목록") {
        let url = browser.currentURL
        let disk = ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.map { $0.precomposedStringWithCanonicalMapping }.sorted()
        DebugSnapshot.log("  \(label) \(Self.relative(url)): \(describeItems(of: browser.activeView))")
        DebugSnapshot.log("  디스크 \(Self.relative(url)): [\(disk.joined(separator: ", "))]")
    }

    /// 편집 중인 이름 입력란의 글자와 선택 범위.
    func logRenameField() {
        guard let field = browser.interactions.renameController.activeField else {
            DebugSnapshot.log("  이름 입력란: 없음")
            return
        }
        let range = field.currentEditor()?.selectedRange
        let selected = range.map { (field.stringValue as NSString).substring(with: $0) } ?? "?"
        let focus = field.window?.firstResponder === field.currentEditor() ? "포커스 있음" : "포커스 없음"
        let place = field.superview is FileCollectionView ? "칸 이름 위에 얹음" : "행의 이름 칸"
        DebugSnapshot.log("  이름 입력란: “\(field.stringValue)”, 선택 “\(selected)”, \(focus), \(place)")
    }

    /// 메뉴 항목의 켜짐과 체크 표시(제목이 있으면 제목도).
    func logMenus(_ entries: [(String, Selector, Int, String?)]) {
        let states = entries.map { title, action, tag, value -> String in
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.tag = tag
            item.representedObject = value
            let enabled = browser.validateMenuItem(item)
            return "\(item.title)\(item.state == .on ? "✓" : "") \(enabled ? "켜짐" : "꺼짐")"
        }
        DebugSnapshot.log("  메뉴: \(states.joined(separator: ", "))")
    }
}
