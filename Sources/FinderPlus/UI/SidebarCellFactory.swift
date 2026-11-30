import AppKit

/// 사이드바 셀 뷰 생성.
@MainActor
enum SidebarCellFactory {
    static let headerIdentifier = NSUserInterfaceItemIdentifier("SidebarHeaderCell")
    static let itemIdentifier = NSUserInterfaceItemIdentifier("SidebarItemCell")
    static let ejectableIdentifier = NSUserInterfaceItemIdentifier("SidebarEjectableCell")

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

    /// 꺼낼 수 있는 볼륨 행: 아이콘, 이름, 끝의 꺼내기 단추. 단추의 대상·액션은 사이드바가 정한다.
    static func makeEjectableCell() -> SidebarEjectableCell {
        let cell = SidebarEjectableCell()
        let button = cell.ejectButton
        button.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(button)
        fill(cell, identifier: ejectableIdentifier, trailing: button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            button.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 16),
            button.heightAnchor.constraint(equalToConstant: 16),
        ])
        return cell
    }

    /// 아이콘과 이름이 있는 행 셀.
    static func makeItemCell() -> NSTableCellView {
        let cell = NSTableCellView()
        fill(cell, identifier: itemIdentifier, trailing: nil)
        return cell
    }

    /// 아이콘과 이름을 넣는다. `trailing`이 있으면 이름이 그 앞에서 끝난다.
    private static func fill(_ cell: NSTableCellView, identifier: NSUserInterfaceItemIdentifier, trailing: NSView?) {
        cell.identifier = identifier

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
            label.trailingAnchor.constraint(equalTo: trailing?.leadingAnchor ?? cell.trailingAnchor, constant: trailing == nil ? -2 : -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
    }

    private static func makeLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}

/// 꺼낼 수 있는 볼륨 행. 단추를 누르면 사이드바가 그 행의 볼륨을 꺼낸다(`outlineView.row(for:)`로 행을 찾는다).
final class SidebarEjectableCell: NSTableCellView {
    let ejectButton: NSButton = {
        let image = NSImage(systemSymbolName: "eject.fill", accessibilityDescription: "꺼내기") ?? NSImage()
        let button = NSButton(image: image, target: nil, action: nil)
        button.isBordered = false
        button.bezelStyle = .inline
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = "꺼내기"
        return button
    }()
}
