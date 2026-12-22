import AppKit

/// 컬럼 보기에서 직접 처리하는 키 입력.
enum ColumnKeyCommand {
    case open      // Return, Enter
    case preview   // Space
    case back      // Delete(Backspace)
    case left      // ←: 앞 컬럼으로
    case right     // →: 선택한 폴더 안으로
    case cancel    // Esc

    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty else { return nil }

        switch event.keyCode {
        case 36, 76: self = .open
        case 49: self = .preview
        case 51: self = .back
        case 123: self = .left
        case 124: self = .right
        case 53: self = .cancel
        default: return nil
        }
    }
}

/// 컬럼 하나의 테이블. 키 입력과 포커스를 컬럼 보기에 알린다.
final class ColumnTableView: ContextMenuTableView {
    /// 처리했으면 true. false면 기본 동작(위/아래 이동, 타입 셀렉트 등)으로 넘긴다.
    var onKeyCommand: ((ColumnKeyCommand) -> Bool)?
    /// 키 입력을 받게 됐을 때(클릭, 키보드 이동).
    var onFocus: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if let command = ColumnKeyCommand(event: event), onKeyCommand?(command) == true {
            return
        }
        super.keyDown(with: event)
    }

    /// 빈 곳을 우클릭하면 그 컬럼으로 포커스를 옮긴다. 앞 컬럼에서 고른 폴더가 메뉴의 대상이 되지 않는다.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        if menu != nil, menuTarget.item == nil { window?.makeFirstResponder(self) }
        return menu
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            onFocus?()
        }
        return accepted
    }
}

/// 컬럼의 행: 아이콘, 이름, 폴더면 오른쪽 끝의 화살표.
final class ColumnCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("columnCell")
    static let iconSize: CGFloat = 16
    /// 이름 외의 가로 여백(아이콘, 간격, 화살표). 너비 맞춤 계산에 쓴다.
    static let chromeWidth: CGFloat = 4 + iconSize + 6 + 4 + 10 + 8

    private let chevron = NSImageView()
    /// 이름 뒤(화살표 앞)의 태그 점·iCloud 상태. 없으면 너비 0.
    let decorationStack = ItemDecorationStack()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier

        let icon = NSImageView()
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        chevron.contentTintColor = .secondaryLabelColor

        for subview in [icon, label, decorationStack, chevron] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        imageView = icon
        textField = label

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSize),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: decorationStack.leadingAnchor, constant: -2),
            decorationStack.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -2),
            decorationStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 10),
        ])
        // 이름 칸은 남는 너비를 채운다(그 자리에서 이름을 고칠 때 입력란이 넓도록). 글자는 왼쪽 정렬이라 보기에는 같다.
        let fill = label.trailingAnchor.constraint(equalTo: decorationStack.leadingAnchor, constant: -2)
        fill.priority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultLow.rawValue + 1)
        fill.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(name: String, icon: NSImage, isFolder: Bool, isDimmed: Bool, font: NSFont) {
        textField?.stringValue = name
        textField?.font = font
        imageView?.image = icon
        chevron.isHidden = !isFolder
        alphaValue = isDimmed ? 0.5 : 1
    }

    /// 선택된 행에서는 화살표도 글자처럼 강조색 위에서 보이게 한다.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            decorationStack.backgroundStyle = backgroundStyle
            chevron.contentTintColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
        }
    }
}
