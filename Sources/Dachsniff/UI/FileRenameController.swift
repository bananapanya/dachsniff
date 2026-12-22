import AppKit
import DachsniffCore

/// 목록의 이름 칸을 그 자리에서 고친다(Finder처럼).
///
/// - 시작하면 확장자를 뺀 이름만 선택한다.
/// - Return이나 다른 곳 클릭: 확정. `RenameValidator`로 검사한다.
///   쓸 수 없는 이름이면 이유를 알리고 다시 편집하게 한다. 확장자 변경·숨김 이름은 확인을 받는다.
/// - Esc: 취소(이름을 되돌린다).
///
/// 편집하는 동안(확인 대화상자가 떠 있는 동안 포함) `isActive`가 참이다. 목록은 그동안 다시 그리지 않는다.
final class FileRenameController: NSObject {
    /// 이름을 확정했을 때. 이미 검사와 확인을 마친 이름이다.
    var onCommit: ((FileItem, String) -> Void)?
    /// 편집이 끝났을 때(확정·취소 모두). 목록이 미뤄 둔 다시 그리기를 하고 포커스를 되찾는다.
    var onEnd: (() -> Void)?
    /// 다시 편집을 시작해야 할 때 그 항목의 이름 칸을 찾는다(검사에 걸려 되돌아갈 때).
    var fieldProvider: ((FileItem) -> NSTextField?)?

    private(set) var item: FileItem?
    private weak var field: NSTextField?
    /// 확인 대화상자 등으로 편집을 잠시 멈춘 상태. 이때 들어오는 편집 끝 알림은 무시한다.
    private var isResolving = false

    /// 편집 중이거나 확인을 기다리는 중.
    var isActive: Bool { item != nil }

    /// 편집 중인 입력란(시나리오가 보여 줄 상태를 적는 데 쓴다).
    var activeField: NSTextField? { item == nil ? nil : field }

    // MARK: - 시작과 끝

    /// `field`에서 `item`의 이름 편집을 시작한다. `text`가 있으면 그 글자로 시작한다(검사에 걸려 돌아온 경우).
    func begin(_ item: FileItem, in field: NSTextField, text: String? = nil) {
        guard let window = field.window else { return }
        self.item = item
        self.field = field
        isResolving = false
        setEditing(true, field)
        field.stringValue = text ?? item.name
        field.delegate = self
        window.makeFirstResponder(field)
        selectBaseName(of: field.stringValue, in: field, hasExtension: !item.isDirectory || item.isPackage)
    }

    /// 지금 입력한 이름으로 확정을 시도한다(Return과 같다).
    func commit() {
        guard let item, let field, !isResolving else { return }
        let text = field.stringValue
        isResolving = true
        stopEditing(field)
        resolve(text, for: item)
    }

    /// 입력을 버리고 끝낸다(Esc와 같다).
    func cancel() {
        guard let item, let field else { return }
        isResolving = true
        field.stringValue = item.name
        stopEditing(field)
        finish()
    }

    /// 다른 폴더로 옮겨 갈 때 끝낸다. 그대로 쓸 수 있는 이름이면 확정하고, 알리거나 물어봐야 하는 이름이면 되돌린다.
    func endWithoutAsking() {
        guard let item, let field else { return }
        guard !isResolving, case .valid(_, let warnings) = RenameValidator.validate(field.stringValue, for: item.url),
              warnings.isEmpty else { return cancel() }
        commit()
    }

    /// 확정한 이름으로 바꾸지 못했을 때, 칸에 남은 새 이름을 원래 이름으로 돌린다.
    func restoreName(of item: FileItem) {
        guard self.item?.url != item.url else { return }
        fieldProvider?(item)?.stringValue = item.name
    }

    /// 스냅샷 시나리오용: 입력란에 글자를 넣고 Return을 누른 것과 같게 한다.
    func submit(_ text: String) {
        guard let field, !isResolving else { return }
        field.stringValue = text
        field.currentEditor()?.string = text
        commit()
    }

    private func finish() {
        if let field {
            field.delegate = nil
            setEditing(false, field)
        }
        item = nil
        field = nil
        isResolving = false
        onEnd?()
    }

    // MARK: - 검사와 확인

    private func resolve(_ text: String, for item: FileItem) {
        switch RenameValidator.validate(text, for: item.url) {
        case .unchanged:
            field?.stringValue = item.name
            finish()
        case .invalid(let problem):
            showAlert(problem.message, buttons: ["확인"]) { [weak self] _ in
                self?.resumeEditing(item, text: text)
            }
        case .valid(let name, let warnings):
            confirm(warnings, name: name, for: item)
        }
    }

    /// 경고를 하나씩 확인받는다. 확장자 변경은 Finder처럼 "유지"와 "사용" 중에 고르게 한다.
    private func confirm(_ warnings: [RenameWarning], name: String, for item: FileItem) {
        guard let warning = warnings.first else {
            field?.stringValue = name
            finish()
            onCommit?(item, name)
            return
        }
        let rest = Array(warnings.dropFirst())
        switch warning {
        case .leadingDot:
            showAlert(warning.message, buttons: ["확인", "취소"]) { [weak self] index in
                if index == 0 {
                    self?.confirm(rest, name: name, for: item)
                } else {
                    self?.resumeEditing(item, text: name)
                }
            }
        case .extensionChanged(let old, let new):
            let keep = old.map { "“.\($0)” 유지" } ?? "확장자 없이 유지"
            let use = new.map { "“.\($0)” 사용" } ?? "확장자 제거"
            showAlert(warning.message, buttons: [keep, use]) { [weak self] index in
                guard let self else { return }
                if index == 1 {
                    self.confirm(rest, name: name, for: item)
                } else {
                    // 원래 확장자로 되돌린 이름을 처음부터 다시 검사한다(그 이름이 이미 있을 수 있다).
                    let base = FinderNaming.split(name).base
                    self.resolve(old.map { "\(base).\($0)" } ?? base, for: item)
                }
            }
        }
    }

    private func resumeEditing(_ item: FileItem, text: String) {
        guard let field = fieldProvider?(item) ?? field, field.window != nil else {
            cancel()
            return
        }
        begin(item, in: field, text: text)
    }

    /// 첫 단추가 기본(Return). `completion`에는 누른 단추의 순서가 온다.
    private func showAlert(_ message: String, buttons: [String], completion: @escaping (Int) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        let handler: (NSApplication.ModalResponse) -> Void = { response in
            completion(response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue)
        }
        if let window = field?.window {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(alert.runModal())
        }
    }

    // MARK: - 입력란 모양

    private func setEditing(_ editing: Bool, _ field: NSTextField) {
        field.isEditable = editing
        field.isSelectable = editing
        field.drawsBackground = editing
        field.backgroundColor = editing ? .textBackgroundColor : .clear
        field.focusRingType = editing ? .exterior : .none
        field.lineBreakMode = editing ? .byClipping : .byTruncatingMiddle
        field.cell?.isScrollable = editing
        if editing { field.textColor = .labelColor }
    }

    /// 편집을 멈추고 포커스를 목록으로 돌려준다(입력란 모양은 끝날 때 되돌린다).
    private func stopEditing(_ field: NSTextField) {
        field.isEditable = false
        if let window = field.window, let editor = field.currentEditor(), window.firstResponder === editor {
            window.makeFirstResponder(field.superview?.enclosingTableView ?? window.contentView)
        }
    }

    private func selectBaseName(of name: String, in field: NSTextField, hasExtension: Bool) {
        let base = FinderNaming.split(name, hasExtension: hasExtension).base
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: (base as NSString).length)
    }
}

// MARK: - NSTextFieldDelegate

extension FileRenameController: NSTextFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            commit()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            cancel()
            return true
        default:
            return false
        }
    }

    /// 다른 곳을 눌러 포커스를 잃으면 Finder처럼 확정한다.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard isActive, !isResolving else { return }
        commit()
    }
}

private extension NSView {
    var enclosingTableView: NSTableView? {
        var view: NSView? = self
        while let current = view {
            if let table = current as? NSTableView { return table }
            view = current.superview
        }
        return nil
    }
}
