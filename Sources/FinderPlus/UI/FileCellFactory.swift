import AppKit

/// 목록 셀 뷰 생성.
@MainActor
enum FileCellFactory {
    static func makeCell(
        identifier: NSUserInterfaceItemIdentifier,
        hasIcon: Bool,
        alignment: NSTextAlignment
    ) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier

        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle
        label.alignment = alignment
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.addSubview(label)
        cell.textField = label

        let labelLeading = hasIcon ? addIcon(to: cell) : cell.leadingAnchor
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: labelLeading, constant: hasIcon ? 6 : 2),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// 아이콘을 붙이고, 라벨이 이어 붙을 앵커를 돌려준다.
    private static func addIcon(to cell: NSTableCellView) -> NSLayoutXAxisAnchor {
        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(icon)
        cell.imageView = icon

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
        ])
        return icon.trailingAnchor
    }
}
