import AppKit
import DachsniffCore

/// 칸 위에 붙이는 Spotlight 검색 막대(⌘F): 검색 필드, 범위("현재 폴더 / 이 Mac"), "내용 포함".
/// 검색은 하지 않고 바뀐 조건만 알린다. 실제 검색은 `SpotlightSearch`로 붙이는 쪽이 한다.
final class SearchBarView: NSView {
    enum Scope: Int {
        case currentFolder = 0
        case thisMac = 1
    }

    struct Criteria: Equatable {
        var text: String
        var scope: Scope
        var includesContent: Bool
    }

    /// 조건이 바뀌었을 때. 입력은 잠깐 모아서(`textDelay`) 알리고, 범위·내용 포함은 바로 알린다.
    var onChange: ((Criteria) -> Void)?
    /// Return. 모으던 입력이 있으면 먼저 `onChange`로 알린 뒤 부른다.
    var onSubmit: ((Criteria) -> Void)?
    /// Esc(필드가 비어 있을 때) 또는 닫기 단추. 막대를 숨기는 것은 붙이는 쪽이 한다.
    var onSave: (() -> Void)?
    var onClose: (() -> Void)?
    /// ↓ 키. 결과 목록으로 포커스를 넘기는 데 쓴다.
    var onMoveDown: (() -> Void)?

    private let field = NSSearchField()
    private let tagLabel = NSTextField(labelWithString: "")
    private let scopeControl = NSSegmentedControl(labels: ["현재 폴더", "이 Mac"], trackingMode: .selectOne, target: nil, action: nil)
    private let contentToggle = NSButton(checkboxWithTitle: "내용 포함", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton()
    private let textDebouncer: Debouncer

    init(textDelay: TimeInterval = 0.25) {
        textDebouncer = Debouncer(delay: textDelay)
        super.init(frame: .zero)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 외부 인터페이스

    var criteria: Criteria {
        get {
            Criteria(
                text: field.stringValue,
                scope: Scope(rawValue: scopeControl.selectedSegment) ?? .currentFolder,
                includesContent: contentToggle.state == .on
            )
        }
        set {
            field.stringValue = newValue.text
            scopeControl.selectedSegment = newValue.scope.rawValue
            contentToggle.state = newValue.includesContent ? .on : .off
        }
    }

    /// 오른쪽에 보이는 짧은 상태(예: "검색 중…", "120개"). 붙이는 쪽이 정한다.
    var statusText: String {
        get { statusLabel.stringValue }
        set { statusLabel.stringValue = newValue }
    }

    /// 사이드바에서 누른 태그. 있으면 필드 앞에 "태그: 이름"이 보이고, 검색 조건에 함께 들어간다. 막대를 닫으면 지운다.
    var filterTag: FinderTag? {
        didSet {
            tagLabel.stringValue = filterTag.map { "태그: \($0.name)" } ?? ""
            tagLabel.isHidden = filterTag == nil
        }
    }

    /// "현재 폴더" 범위에 보일 폴더 이름(도움말용).
    var currentFolderName: String? {
        didSet {
            scopeControl.setToolTip(currentFolderName.map { "\"\($0)\" 폴더와 그 아래" }, forSegment: Scope.currentFolder.rawValue)
        }
    }

    /// 검색 필드에 포커스를 주고 내용을 모두 선택한다.
    func focus() {
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    // MARK: - 구성

    @objc private func saveSearch() { onSave?() }

    private func setUp() {
        field.placeholderString = "Spotlight 검색"
        field.sendsSearchStringImmediately = true
        field.delegate = self
        field.target = self
        field.action = #selector(textChanged(_:))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)

        scopeControl.selectedSegment = Scope.currentFolder.rawValue
        scopeControl.controlSize = .small
        scopeControl.target = self
        scopeControl.action = #selector(optionChanged(_:))

        contentToggle.controlSize = .small
        contentToggle.target = self
        contentToggle.action = #selector(optionChanged(_:))
        contentToggle.toolTip = "파일 이름뿐 아니라 내용에 낱말이 있는 파일도 찾습니다."

        tagLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        tagLabel.textColor = .secondaryLabelColor
        tagLabel.isHidden = true

        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "검색 닫기")
        closeButton.contentTintColor = .tertiaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked(_:))
        closeButton.toolTip = "검색 닫기"

        let save = NSButton(title: "저장…", target: self, action: #selector(saveSearch))
        save.controlSize = .small
        save.toolTip = "스마트 폴더로 저장"
        let stack = NSStackView(views: [tagLabel, field, scopeControl, contentToggle, statusLabel, save, closeButton])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        stack.setCustomSpacing(12, after: contentToggle)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
        ])
    }

    // MARK: - 액션

    @objc private func textChanged(_ sender: Any?) {
        textDebouncer.schedule { [weak self] in
            guard let self else { return }
            self.onChange?(self.criteria)
        }
    }

    @objc private func optionChanged(_ sender: Any?) {
        textDebouncer.cancel()
        onChange?(criteria)
    }

    @objc private func closeClicked(_ sender: Any?) {
        textDebouncer.cancel()
        onClose?()
    }
}

// MARK: - NSSearchFieldDelegate

extension SearchBarView: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            textDebouncer.cancel()
            onChange?(criteria)
            onSubmit?(criteria)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            // 글자가 있으면 기본 동작(지우기)에 맡기고, 비어 있으면 막대를 닫는다.
            guard field.stringValue.isEmpty else { return false }
            onClose?()
            return true
        case #selector(NSResponder.moveDown(_:)):
            guard let onMoveDown else { return false }
            onMoveDown()
            return true
        default:
            return false
        }
    }
}
