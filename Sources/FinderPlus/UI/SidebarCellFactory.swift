import AppKit

/// 사이드바 셀 뷰 생성.
@MainActor
enum SidebarCellFactory {
    static let headerIdentifier = NSUserInterfaceItemIdentifier("SidebarHeaderCell")
    static let itemIdentifier = NSUserInterfaceItemIdentifier("SidebarItemCell")

    /// 묶음 제목 셀("즐겨찾기", "위치").
    static func makeHeaderCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = headerIdentifier

        let label = makeLabel()
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.textColor = .secondaryLabelColor
        cell.addSubview(label)
        cell.textField = label

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// 아이콘과 이름이 있는 행 셀.
    static func makeItemCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = itemIdentifier

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        cell.addSubview(icon)
        cell.imageView = icon

        let label = makeLabel()
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        cell.addSubview(label)
        cell.textField = label

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private static func makeLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}
