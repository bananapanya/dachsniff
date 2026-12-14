import AppKit
import DachsniffCore

/// "공유 및 권한": 소유자·그룹·모든 사람 줄마다 접근 수준 팝업.
/// 소유자가 아니면 팝업을 끄고 이유를 적는다(바꾸려 해도 시스템이 거절한다).
final class InfoPermissionsSection: NSStackView {
    var onAccessChange: ((PermissionClass, FileAccess) -> Void)?

    private let classes: [PermissionClass] = [.owner, .group, .others]
    private var popups: [PermissionClass: NSPopUpButton] = [:]
    private var nameFields: [PermissionClass: NSTextField] = [:]
    private let note = NSTextField(wrappingLabelWithString: "")
    private var choices: [PermissionClass: [FileAccess]] = [:]

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6

        var rows: [[NSView]] = [[Self.heading("이름"), Self.heading("권한")]]
        for permissionClass in classes {
            let name = NSTextField(labelWithString: "")
            name.font = InfoForm.font
            name.lineBreakMode = .byTruncatingTail
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.controlSize = .small
            popup.font = InfoForm.font
            popup.target = self
            popup.action = #selector(popupChanged(_:))
            nameFields[permissionClass] = name
            popups[permissionClass] = popup
            rows.append([name, popup])
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 6
        grid.columnSpacing = 8
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).width = 142
        grid.column(at: 1).xPlacement = .fill
        grid.widthAnchor.constraint(equalToConstant: InfoForm.width).isActive = true
        addArrangedSubview(grid)

        note.font = InfoForm.font
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = InfoForm.width
        addArrangedSubview(note)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func update(_ info: FileInfo) {
        let isOwner = info.ownerName == NSUserName() || getuid() == 0
        nameFields[.owner]?.stringValue = info.ownerName.map { $0 == NSUserName() ? "\($0)(나)" : $0 } ?? "소유자"
        nameFields[.group]?.stringValue = info.groupName ?? "그룹"
        nameFields[.others]?.stringValue = "모든 사람"

        for permissionClass in classes {
            guard let popup = popups[permissionClass] else { continue }
            let current = info.permissions?.access(for: permissionClass)
            let options = FileAccess.choices(isDirectory: info.isDirectory, current: current)
            choices[permissionClass] = options
            popup.removeAllItems()
            popup.addItems(withTitles: options.map(\.title))
            if let current, let index = options.firstIndex(of: current) { popup.selectItem(at: index) }
            popup.isEnabled = isOwner && info.permissions != nil
            popup.setAccessibilityLabel("\(nameFields[permissionClass]?.stringValue ?? "") 권한")
        }

        if info.permissions == nil {
            note.stringValue = "권한 정보를 읽을 수 없습니다."
        } else if !isOwner {
            note.stringValue = "소유자만 권한을 바꿀 수 있습니다."
        } else if info.isLocked {
            note.stringValue = "잠긴 항목은 잠금을 풀어야 권한을 바꿀 수 있습니다."
        } else {
            note.stringValue = ""
        }
        note.isHidden = note.stringValue.isEmpty
    }

    @objc private func popupChanged(_ sender: NSPopUpButton) {
        guard let permissionClass = popups.first(where: { $0.value === sender })?.key,
              let options = choices[permissionClass],
              options.indices.contains(sender.indexOfSelectedItem) else { return }
        onAccessChange?(permissionClass, options[sender.indexOfSelectedItem])
    }

    private static func heading(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        return field
    }
}
