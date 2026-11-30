import AppKit

/// 경로 바. 평소에는 브레드크럼, 편집 시에는 텍스트 입력으로 전환한다.
final class PathBarController: NSViewController {
    /// 브레드크럼의 구성 요소를 클릭했을 때.
    var onSelect: ((URL) -> Void)?
    /// 입력한 경로를 확정했을 때. 이동에 성공하면 true를 돌려준다.
    var onSubmit: ((String) -> Bool)?
    /// Return/Esc로 편집을 끝냈을 때. 포커스를 되돌리는 용도.
    var onFinishEditing: (() -> Void)?

    private let pathControl = NSPathControl()
    private let textField = NSTextField()
    private var currentURL: URL?
    private var isEditingPath = false

    // MARK: - 외부 인터페이스

    func show(_ url: URL) {
        currentURL = url
        pathControl.url = url
    }

    func beginEditing() {
        guard !isEditingPath, let url = currentURL else { return }
        isEditingPath = true
        textField.stringValue = url.path
        setEditingVisible(true)
        view.window?.makeFirstResponder(textField)
    }

    // MARK: - 뷰 구성

    override func loadView() {
        let background = PathBarBackgroundView()
        background.wantsLayer = true
        background.onClick = { [weak self] in
            self?.beginEditing()
        }
        view = background
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configurePathControl()
        configureTextField()
        layoutContents()
    }

    private func configurePathControl() {
        pathControl.pathStyle = .standard
        pathControl.isEditable = false
        pathControl.target = self
        pathControl.action = #selector(pathItemClicked)
        pathControl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pathControl.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    }

    private func configureTextField() {
        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.usesSingleLineMode = true
        textField.lineBreakMode = .byTruncatingHead
        textField.cell?.isScrollable = true
        textField.delegate = self
        textField.isHidden = true
    }

    private func layoutContents() {
        let contents: [NSView] = [pathControl, textField]
        for content in contents {
            content.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(content)
        }
        NSLayoutConstraint.activate([
            view.heightAnchor.constraint(equalToConstant: 26),
            pathControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            pathControl.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -6),
            pathControl.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            textField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            textField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            textField.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    // MARK: - 편집 흐름

    @objc private func pathItemClicked() {
        guard let url = pathControl.clickedPathItem?.url else {
            beginEditing()
            return
        }
        onSelect?(url)
    }

    private func commit() {
        guard onSubmit?(textField.stringValue) == true else {
            NSSound.beep()
            return
        }
        finishEditing(restoreFocus: true)
    }

    private func finishEditing(restoreFocus: Bool) {
        guard isEditingPath else { return }
        isEditingPath = false
        // 입력 필드를 숨기기 전에 포커스를 먼저 옮긴다.
        if restoreFocus {
            onFinishEditing?()
        }
        setEditingVisible(false)
    }

    private func setEditingVisible(_ editing: Bool) {
        textField.isHidden = !editing
        pathControl.isHidden = editing
    }
}

// MARK: - NSTextFieldDelegate

extension PathBarController: NSTextFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commit()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            finishEditing(restoreFocus: true)
            return true
        }
        return false
    }

    /// 다른 곳을 클릭해 포커스를 잃은 경우. 포커스는 건드리지 않고 표시만 되돌린다.
    func controlTextDidEndEditing(_ notification: Notification) {
        finishEditing(restoreFocus: false)
    }
}
