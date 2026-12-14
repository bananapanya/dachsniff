import AppKit

/// 사이드바 셀 뷰 생성.
@MainActor
enum SidebarCellFactory {
    static let headerIdentifier = NSUserInterfaceItemIdentifier("SidebarHeaderCell")
    static let itemIdentifier = NSUserInterfaceItemIdentifier("SidebarItemCell")
    static let ejectableIdentifier = NSUserInterfaceItemIdentifier("SidebarEjectableCell")

    /// 묶음 제목 셀("즐겨찾기", "위치").
    static func makeHeaderCell() -> SidebarHeaderCell {
        let cell = SidebarHeaderCell()
        cell.identifier = headerIdentifier

        let label = cell.heading
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.textColor = .secondaryLabelColor
        cell.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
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
            button.widthAnchor.constraint(equalToConstant: 20),
            button.heightAnchor.constraint(equalToConstant: 20),
        ])
        return cell
    }

    /// 아이콘과 이름이 있는 행 셀.
    static func makeItemCell() -> SidebarItemCell {
        let cell = SidebarItemCell()
        fill(cell, identifier: itemIdentifier, trailing: nil)
        return cell
    }

    /// 아이콘과 이름을 넣는다. `trailing`이 있으면 이름이 그 앞에서 끝난다.
    private static func fill(_ cell: NSTableCellView, identifier: NSUserInterfaceItemIdentifier, trailing: NSView?) {
        cell.identifier = identifier

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        cell.addSubview(icon)
        cell.imageView = icon

        let label = makeLabel()
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        cell.addSubview(label)
        cell.textField = label

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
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

/// 소스 목록의 기본 선택은 별도 재질로 그려진다. 투명한 행 위에 테마 색을 한 번만 입힌다.
final class SidebarRowView: NSTableRowView {
    override var isSelected: Bool {
        didSet { if isSelected != oldValue { needsDisplay = true } }
    }

    override var isEmphasized: Bool {
        didSet { if isEmphasized != oldValue { needsDisplay = true } }
    }

    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        isSelected && isEmphasized ? .emphasized : .normal
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isSelected, !isTargetForDropOperation else { return super.drawBackground(in: dirtyRect) }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let inactive = Theme.accent.withAlphaComponent(dark ? 0.35 : 0.15)
        (isEmphasized ? Theme.selection : inactive).setFill()
        let rect = bounds.insetBy(dx: 8, dy: 0)
        let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        path.fill()
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            NSColor.labelColor.setStroke()
            path.stroke()
        }
    }
}

/// `textField`에 연결하면 소스 목록의 기본 묶음 색이 덧씌워져 어두운 테마에서 읽기 어렵다.
final class SidebarHeaderCell: NSTableCellView {
    let heading = NSTextField(labelWithString: "")
}

/// 기본 위치는 항목을 구별할 수 있는 기호로, 사용자 폴더와 태그는 고유 아이콘으로 표시한다.
class SidebarItemCell: NSTableCellView {
    private static let favoriteSymbols: [String: String] = {
        let manager = FileManager.default
        var symbols = [manager.homeDirectoryForCurrentUser.path: "house", "/Applications": "square.grid.2x2"]
        let directories: [FileManager.SearchPathDirectory: String] = [
            .desktopDirectory: "desktopcomputer", .documentDirectory: "doc",
            .downloadsDirectory: "arrow.down.circle", .picturesDirectory: "photo",
            .musicDirectory: "music.note", .moviesDirectory: "film"
        ]
        for (directory, symbol) in directories {
            if let path = manager.urls(for: directory, in: .userDomainMask).first?.path {
                symbols[path] = symbol
            }
        }
        return symbols
    }()

    private static let symbolColor = Theme.dynamic("theme.sidebarSymbol") { isDark, palette in
        guard let palette else { return .controlAccentColor }
        let color = NSColor(palette.accent.color(isDark: isDark))
        return isDark ? color.blended(withFraction: 0.4, of: .white) ?? color : color
    }

    func showIcon(for item: SidebarItem) {
        let symbol: String?
        switch item.kind {
        case .favorite(let url): symbol = Self.favoriteSymbols[url.path]
        case .volume(let volume):
            symbol = volume.isNetwork ? "server.rack" : volume.isInternal ? "internaldrive" : "externaldrive"
        default: symbol = nil
        }
        imageView?.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: item.title) } ?? item.icon
        updateTint()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateTint() }
    }

    private func updateTint() {
        let tint = backgroundStyle == .emphasized ? NSColor.alternateSelectedControlTextColor : Self.symbolColor
        imageView?.contentTintColor = imageView?.image?.isTemplate == true ? tint : nil
    }
}

/// 꺼낼 수 있는 볼륨 행. 단추를 누르면 사이드바가 그 행의 볼륨을 꺼낸다(`outlineView.row(for:)`로 행을 찾는다).
final class SidebarEjectableCell: SidebarItemCell {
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
