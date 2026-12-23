import AppKit
import DachsniffCore

// MARK: - 이름으로 골라 보기
//
// 현재 폴더 필터와 같은 규칙(낱말, 한글 초성)으로 상대 경로를 거른다. 아무것도 고르지 않고 복사하면 보이는 줄만 복사하므로,
// 이름으로 거른 뒤 한꺼번에 복사할 수 있다.

extension FolderCompareViewController: NSSearchFieldDelegate {
    func setUpNameField() {
        nameField.placeholderString = "이름 또는 초성"
        nameField.toolTip = "이름이나 폴더, 한글 초성으로 찾기 (⌘F)"
        nameField.setAccessibilityLabel("비교 결과에서 찾기")
        nameField.delegate = self
        nameField.target = self
        nameField.action = #selector(nameFilterChanged(_:))
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let width = nameField.widthAnchor.constraint(equalToConstant: 190)
        width.priority = .defaultLow
        NSLayoutConstraint.activate([width, nameField.widthAnchor.constraint(greaterThanOrEqualToConstant: 110)])
    }

    /// ⌘F. 탐색 화면의 찾기와 선택자 이름이 같아 메뉴의 명령을 그대로 받는다.
    @objc func findInPane(_ sender: Any?) {
        view.window?.makeFirstResponder(nameField)
        nameField.currentEditor()?.selectAll(nil)
    }

    @objc private func nameFilterChanged(_ sender: Any?) {
        setNameFilter(nameField.stringValue)
    }

    func setNameFilter(_ text: String) {
        if nameField.stringValue != text { nameField.stringValue = text }
        guard text != nameMatcher.text else { return }
        nameMatcher.text = text
        showRows()
        updateControls()
        results.scrollToTop()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            setNameFilter("")
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)):
            // 줄을 대신 고르지는 않는다. 고르면 단추가 "보이는 것 모두"에서 "고른 것 하나"로 바뀐다.
            setNameFilter(textView.string)
        default:
            return false
        }
        view.window?.makeFirstResponder(results.tableView)
        return true
    }
}
