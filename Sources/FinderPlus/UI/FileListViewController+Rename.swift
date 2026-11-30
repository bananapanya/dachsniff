import AppKit
import FinderPlusCore

// MARK: - 그 자리 이름 변경
//
// 시작: 메뉴(F2, "이름 변경"), 새 폴더 직후, 이미 혼자 선택된 이름을 천천히 다시 누르기.
// 편집과 검사는 `FileRenameController`가 한다. 여기서는 칸을 찾아 넘기고, 편집하는 동안 미룬 목록을 반영한다.

extension FileListViewController {
    func configureRename() {
        renameController.onCommit = { [weak self] item, name in
            self?.onRename?(item, name)
        }
        renameController.onEnd = { [weak self] in
            self?.renamingDidEnd()
        }
        renameController.fieldProvider = { [weak self] item in
            self?.nameField(for: item.url)
        }
        tableView.onSlowClick = { [weak self] row, point in
            self?.slowClick(row: row, at: point)
        }
    }

    var isRenaming: Bool { renameController.isActive }

    /// `url` 항목의 이름 편집을 시작한다. 목록에 없으면 false.
    @discardableResult
    func beginRenaming(_ url: URL) -> Bool {
        guard !isRenaming, let row = row(of: url), let item = item(at: row) else { return false }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        guard let field = nameCell(atRow: row)?.textField else { return false }
        renameController.begin(item, in: field)
        return true
    }

    /// 스냅샷 시나리오용: 편집 중인 이름을 `text`로 바꾸고 Return을 누른 것과 같게 한다.
    func submitRename(_ text: String) {
        renameController.submit(text)
    }

    /// 편집 중인 입력란(시나리오가 보여 줄 상태를 적는 데 쓴다).
    var renamingField: NSTextField? {
        guard let item = renameController.item else { return nil }
        return nameField(for: item.url)
    }

    private func nameField(for url: URL) -> NSTextField? {
        guard let row = row(of: url) else { return nil }
        return nameCell(atRow: row)?.textField
    }

    private func renamingDidEnd() {
        if let deferred = deferredShow {
            deferredShow = nil
            show(deferred.items, keepingState: deferred.keepingState)
        }
        if view.window?.firstResponder !== tableView {
            focus()
        }
    }

    /// 이름 글자 위를 눌렀을 때만 시작한다(아이콘이나 빈 곳은 아니다. Finder와 같다).
    private func slowClick(row: Int, at point: NSPoint) {
        guard let item = item(at: row), let field = nameCell(atRow: row)?.textField else { return }
        let frame = field.convert(field.bounds, to: tableView)
        let textWidth = field.attributedStringValue.size().width + 6
        guard point.x >= frame.minX, point.x <= frame.minX + textWidth, abs(point.y - frame.midY) <= tableView.rowHeight / 2 else {
            return
        }
        beginRenaming(item.url)
    }
}
