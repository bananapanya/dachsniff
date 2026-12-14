import AppKit

/// 목록 셀 뷰 생성.
@MainActor
enum FileCellFactory {
    /// 이름 칸(`hasIcon`)은 끝에 태그 점·iCloud 상태 자리가 있는 `FileNameCellView`다.
    static func makeCell(
        identifier: NSUserInterfaceItemIdentifier,
        hasIcon: Bool,
        alignment: NSTextAlignment,
        trailingInset: CGFloat = 2
    ) -> NSTableCellView {
        let nameCell = hasIcon ? FileNameCellView() : nil
        let cell = nameCell ?? NSTableCellView()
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
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        guard let nameCell else {
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -trailingInset).isActive = true
            return cell
        }
        // 장식이 없으면 쌓인 뷰의 너비가 0이라 이름이 칸 끝까지 간다.
        let stack = nameCell.decorationStack
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            label.trailingAnchor.constraint(equalTo: stack.leadingAnchor, constant: -2),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// 아이콘을 붙이고, 라벨이 이어 붙을 앵커를 돌려준다.
    private static func addIcon(to cell: NSTableCellView) -> NSLayoutXAxisAnchor {
        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(icon)
        cell.imageView = icon

        let leading = icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2)
        (cell as? FileNameCellView)?.iconLeading = leading
        NSLayoutConstraint.activate([
            leading,
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
        ])
        return icon.trailingAnchor
    }
}
