import AppKit

/// 경로 바. 평소에는 브레드크럼, 편집 시에는 텍스트 입력으로 전환한다.
/// 입력하는 동안 경로 자동완성(`PathCompletionController`) 목록을 경로 바 아래에 띄운다(Tab 채우기, ↑↓ 고르기,
/// Return 이동, Esc 목록 닫기 → 한 번 더 Esc 편집 취소).
final class PathBarController: NSViewController {
    /// 브레드크럼의 구성 요소를 클릭했을 때.
    var onSelect: ((URL) -> Void)?
    /// 입력한 경로를 확정했을 때. 이동에 성공하면 true를 돌려준다.
    var onSubmit: ((String) -> Bool)?
    /// Return/Esc로 편집을 끝냈을 때. 포커스를 되돌리는 용도.
    var onFinishEditing: (() -> Void)?

    private let pathControl = NSPathControl()
    private let textField = NSTextField()
    private lazy var completion: PathCompletionController = {
        let completion = PathCompletionController(textField: textField)
        completion.anchorView = view
        return completion
    }()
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

    /// 스냅샷 시나리오용: 경로 입력란과 자동완성(키 입력을 delegate와 같은 경로로 흉내 낸다).
    var inputField: NSTextField { textField }
    var completionController: PathCompletionController { completion }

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
        // 자동완성이 방금 넣은 글자는 아직 필드 편집기에만 있을 수 있다.
        let text = (textField.currentEditor() as? NSTextView)?.string ?? textField.stringValue
        guard onSubmit?(text) == true else {
            NSSound.beep()
            return
        }
        finishEditing(restoreFocus: true)
    }

    private func finishEditing(restoreFocus: Bool) {
        guard isEditingPath else { return }
        isEditingPath = false
        completion.endEditing()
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
    func controlTextDidChange(_ notification: Notification) {
        completion.textDidChange()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // 자동완성이 먼저 받는다(Tab, ↑↓, 목록이 열린 동안의 Esc). Return은 강조된 후보를 넣은 뒤 아래에서 이동한다.
        if completion.handleCommand(commandSelector) { return true }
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
        completion.endEditing()
        finishEditing(restoreFocus: false)
    }
}
