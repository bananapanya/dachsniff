import AppKit
import DachsniffCore

/// "추가 정보": 다운로드 위치과 별칭·링크의 원본. 보여줄 것이 없으면 `hasContent`가 false다.
final class InfoMoreSection: NSStackView {
    private let whereFromField = InfoForm.value()
    private let targetField = InfoForm.value()
    private var grid: NSGridView!
    private(set) var hasContent = false

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        grid = InfoForm.grid([("다운로드 위치", whereFromField), ("원본", targetField)])
        addArrangedSubview(grid)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func update(_ info: FileInfo) {
        whereFromField.stringValue = info.whereFroms.joined(separator: "\n")
        grid.row(at: 0).isHidden = info.whereFroms.isEmpty

        let isLink = info.isAlias || info.isSymbolicLink
        if let target = info.linkTarget {
            targetField.stringValue = (target.path as NSString).abbreviatingWithTildeInPath
        } else {
            targetField.stringValue = "원본을 찾을 수 없음"
        }
        grid.row(at: 1).isHidden = !isLink
        hasContent = !info.whereFroms.isEmpty || isLink
    }
}

/// "이름 및 확장자": 이름(읽기 전용)과 "확장자 가리기".
final class InfoNameSection: NSStackView {
    var onExtensionHiddenChange: ((Bool) -> Void)?

    private let nameField = NSTextField(labelWithString: "")
    private lazy var hideExtensionBox = InfoForm.checkbox("확장자 가리기", target: self, action: #selector(toggled))

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        nameField.isEditable = false
        nameField.isSelectable = true
        nameField.font = InfoForm.font
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.setAccessibilityLabel("이름")
        addArrangedSubview(nameField)
        addArrangedSubview(hideExtensionBox)
        nameField.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func update(_ info: FileInfo) {
        nameField.stringValue = info.fileName
        nameField.toolTip = info.fileName
        hideExtensionBox.state = info.isExtensionHidden ? .on : .off
        hideExtensionBox.isEnabled = !info.pathExtension.isEmpty
    }

    @objc private func toggled() {
        onExtensionHiddenChange?(hideExtensionBox.state == .on)
    }
}

/// "설명": Finder 코멘트. 편집이 끝나거나 창을 닫을 때 바뀐 경우에만 `onCommit`을 부른다.
final class InfoCommentSection: NSScrollView, NSTextViewDelegate {
    var onCommit: ((String) -> Void)?

    private let textView = NSTextView()
    private var savedText = ""

    init() {
        super.init(frame: .zero)
        borderType = .noBorder
        Theme.roundContent(self)
        layer?.cornerRadius = 8
        backgroundColor = Theme.surface
        textView.backgroundColor = Theme.surface
        textView.textColor = .textColor
        hasVerticalScroller = true
        autohidesScrollers = true
        textView.font = InfoForm.font
        textView.isRichText = false
        textView.allowsUndo = true
        textView.delegate = self
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel("설명")
        documentView = textView
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 54).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    /// 사용자가 입력하는 중이면 덮어쓰지 않는다.
    func update(_ comment: String?) {
        let text = comment ?? ""
        let isEditing = textView.window?.firstResponder === textView
        guard !isEditing || textView.string == savedText else { return }
        savedText = text
        if textView.string != text { textView.string = text }
    }

    func commitIfNeeded() {
        let text = textView.string
        guard text != savedText else { return }
        savedText = text
        onCommit?(text)
    }

    func textDidEndEditing(_ notification: Notification) {
        commitIfNeeded()
    }
}
