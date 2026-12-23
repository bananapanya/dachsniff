import AppKit
import DachsniffCore

extension BrowserViewController {
    func batchRename(_ items: [FileItem]) {
        guard let window = view.window else { return }
        BatchRenameDialog(items).show(in: window) { [weak self] changes in
            self?.perform(.batchRename(changes))
        }
    }
}

@MainActor
private final class BatchRenameDialog: NSObject, NSTextFieldDelegate {
    private let items: [FileItem]
    private let find = NSTextField(string: "")
    private let replacement = NSTextField(string: "")
    private let prefix = NSTextField(string: "")
    private let suffix = NSTextField(string: "")
    private let number = NSButton(checkboxWithTitle: "시작 번호", target: nil, action: nil)
    private let start = NSTextField(string: "1")
    private let stamp = NSButton(checkboxWithTitle: "오늘 날짜 추가", target: nil, action: nil)
    private let today = Date()
    private let preview = NSTextView()
    private let alert = NSAlert()
    private var changes: [RenameChange] = []

    init(_ items: [FileItem]) {
        self.items = items
        super.init()
    }

    func show(in window: NSWindow, submit: @escaping ([RenameChange]) -> Void) {
        alert.messageText = "\(BrowserStatusText.count(items.count))개 항목 이름 변경"
        alert.informativeText = "확장자는 유지됩니다. 시작 번호를 지정하면 목록 순서대로 번호가 붙습니다."
        alert.addButton(withTitle: "변경")
        alert.addButton(withTitle: "취소")
        let fields = [find, replacement, prefix, suffix, start]
        for field in fields {
            field.delegate = self
            field.widthAnchor.constraint(equalToConstant: 164).isActive = true
        }
        for button in [number, stamp] {
            button.target = self
            button.action = #selector(updatePreview)
        }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "찾기"), find, NSTextField(labelWithString: "바꾸기"), replacement],
            [NSTextField(labelWithString: "앞에 추가"), prefix, NSTextField(labelWithString: "뒤에 추가"), suffix],
            [number, start, stamp, NSGridCell.emptyContentView]
        ])
        grid.row(at: 2).mergeCells(in: NSRange(location: 2, length: 2))
        grid.rowAlignment = .firstBaseline
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        preview.isEditable = false
        preview.font = .systemFont(ofSize: 12)
        preview.backgroundColor = Theme.field
        preview.textContainerInset = NSSize(width: 5, height: 5)
        preview.isVerticallyResizable = true
        preview.autoresizingMask = [.width]
        scroll.documentView = preview
        scroll.heightAnchor.constraint(equalToConstant: 195).isActive = true
        let stack = NSStackView(views: [grid, NSTextField(labelWithString: "변경 전  →  변경 후"), scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        scroll.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
        // 경고 창은 보조 뷰의 프레임 크기만 본다. 입력란은 경고 창에 들어가면 더 높아지므로 넣은 뒤에 한 번 더 잰다.
        let accessory = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        accessory.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: accessory.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: accessory.trailingAnchor),
            stack.topAnchor.constraint(equalTo: accessory.topAnchor),
            stack.bottomAnchor.constraint(equalTo: accessory.bottomAnchor),
        ])
        accessory.frame.size = accessory.fittingSize
        alert.accessoryView = accessory
        alert.layout()
        accessory.frame.size = accessory.fittingSize
        alert.layout()
        accessory.layoutSubtreeIfNeeded()
        preview.frame.size = scroll.contentSize
        alert.window.initialFirstResponder = find
        updatePreview()
        alert.beginSheetModal(for: window) { [self] response in
            if response == .alertFirstButtonReturn { submit(changes) }
        }
    }

    func controlTextDidChange(_ obj: Notification) { updatePreview() }

    @objc private func updatePreview() {
        start.isEnabled = number.state == .on
        var rule = BatchRename()
        rule.find = find.stringValue
        rule.replacement = replacement.stringValue
        rule.prefix = prefix.stringValue
        rule.suffix = suffix.stringValue
        rule.start = start.isEnabled ? Int(start.stringValue) : nil
        rule.date = stamp.state == .on ? today : nil
        changes = rule.preview(items)
        var valid = !start.isEnabled || (0...999_999_999).contains(rule.start ?? -1)
        var changed = false
        preview.string = changes.map { change in
            let before = change.url.lastPathComponent
            if before != change.name { changed = true }
            var line = "\(before)  →  \(change.name)"
            switch RenameValidator.validate(change.name, currentName: before, hasExtension: false, isTaken: { _ in false }) {
            case .invalid(let error):
                line += "  ·  " + error.message
                valid = false
            case .valid(_, let warnings):
                if !warnings.isEmpty { line += "  ·  숨김 항목" }
            case .unchanged: break
            }
            return line
        }.joined(separator: "\n")
        alert.buttons.first?.isEnabled = valid && changed
    }
}
