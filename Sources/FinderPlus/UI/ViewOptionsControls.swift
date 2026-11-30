import AppKit
import FinderPlusCore

/// 보기 옵션 패널의 조절기들. 보기 방식마다 보이는 조절기가 다르다.
final class ViewOptionsControls: NSObject {
    var onUserChange: (() -> Void)?
    var onUseAsDefaults: (() -> Void)?
    var onResetFolder: (() -> Void)?

    private static let sortKeys: [(SortKey, String)] = [
        (.name, "이름"), (.kind, "종류"), (.modified, "수정일"), (.created, "생성일"), (.size, "크기"),
    ]

    private let sortPopup = NSPopUpButton()
    private let orderPopup = NSPopUpButton()
    private let groupPopup = NSPopUpButton()
    private let iconSlider = NSSlider()
    private let iconValueLabel = NSTextField(labelWithString: "")
    private let textSizePopup = NSPopUpButton()
    private let previewCheck = NSButton(checkboxWithTitle: "미리보기 표시", target: nil, action: nil)
    private var columnChecks: [(ListColumn, NSButton)] = []

    override init() {
        super.init()
        configure()
    }

    // MARK: - 구성

    private func configure() {
        for (key, title) in Self.sortKeys {
            sortPopup.addItem(withTitle: title)
            sortPopup.lastItem?.representedObject = key.rawValue
        }
        orderPopup.addItems(withTitles: ["오름차순", "내림차순"])
        for grouping in Grouping.allCases {
            groupPopup.addItem(withTitle: grouping.title)
            groupPopup.lastItem?.representedObject = grouping.rawValue
        }
        for size in ViewSettings.textSizeRange {
            textSizePopup.addItem(withTitle: "\(size)pt")
            textSizePopup.lastItem?.tag = size
        }
        iconSlider.minValue = ViewSettings.iconSizeRange.lowerBound
        iconSlider.maxValue = ViewSettings.iconSizeRange.upperBound
        iconSlider.isContinuous = true
        iconSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        iconValueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        iconValueLabel.textColor = .secondaryLabelColor
        columnChecks = ListColumn.allCases.filter { !$0.isRequired }.map { column in
            (column, NSButton(checkboxWithTitle: column.title, target: nil, action: nil))
        }

        let controls: [NSControl] = [sortPopup, orderPopup, groupPopup, iconSlider, textSizePopup, previewCheck]
            + columnChecks.map(\.1)
        for control in controls {
            control.target = self
            control.action = #selector(controlChanged(_:))
        }
    }

    /// 보기 방식에 맞는 내용 뷰를 새로 만든다. 조절기 객체는 재사용한다.
    func build(for mode: ViewMode) -> NSView {
        var rows: [[NSView]] = [
            [label("정렬 기준:"), sortPopup],
            [label("순서:"), orderPopup],
        ]
        if mode == .list || mode == .icon {
            rows.append([label("그룹:"), groupPopup])
        }
        // 갤러리의 필름 띠는 크기가 정해져 있어 아이콘 보기에서만 크기를 고른다.
        if mode == .icon {
            let sliderRow = NSStackView(views: [iconSlider, iconValueLabel])
            sliderRow.spacing = 6
            rows.append([label("아이콘 크기:"), sliderRow])
        }
        if mode != .gallery {
            rows.append([label("텍스트 크기:"), textSizePopup])
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline

        var sections: [NSView] = [title(for: mode), grid]
        if mode == .list {
            let header = label("표시할 컬럼:")
            header.alignment = .left
            let checks = NSStackView(views: columnChecks.map(\.1))
            checks.orientation = .vertical
            checks.alignment = .leading
            checks.spacing = 4
            checks.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
            sections += [separator(), header, checks]
        }
        previewCheck.title = mode == .column ? "미리보기 컬럼 표시" : "미리보기 표시"
        sections += [separator(), previewCheck, separator(), buttons()]

        let stack = NSStackView(views: sections)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 18, bottom: 16, right: 18)
        for section in sections where section is NSBox {
            section.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true
        }
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
        return stack
    }

    private func title(for mode: ViewMode) -> NSTextField {
        let field = NSTextField(labelWithString: "\(mode.title) 보기")
        field.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return field
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        return field
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func buttons() -> NSView {
        let useDefaults = NSButton(title: "기본값으로 사용", target: self, action: #selector(useAsDefaults))
        let reset = NSButton(title: "이 폴더 초기화", target: self, action: #selector(resetFolder))
        let row = NSStackView(views: [useDefaults, reset])
        row.spacing = 8
        return row
    }

    // MARK: - 값 주고받기

    func update(from settings: ViewSettings) {
        sortPopup.selectItem(at: Self.sortKeys.firstIndex { $0.0 == settings.sortKey } ?? 0)
        orderPopup.selectItem(at: settings.sortAscending ? 0 : 1)
        groupPopup.selectItem(at: Grouping.allCases.firstIndex(of: settings.grouping) ?? 0)
        iconSlider.doubleValue = settings.iconSize
        iconValueLabel.stringValue = "\(Int(settings.iconSize))pt"
        textSizePopup.selectItem(withTag: settings.textSize)
        previewCheck.state = settings.showsPreview ? .on : .off
        for (column, check) in columnChecks {
            check.state = settings.listColumns.isVisible(column) ? .on : .off
        }
    }

    func read(into settings: inout ViewSettings) {
        // 컬럼을 먼저 켜고 끈 뒤 정렬을 맞춘다(새로 켠 컬럼의 정렬 표시까지 맞추기 위해).
        for (column, check) in columnChecks where (check.state == .on) != settings.listColumns.isVisible(column) {
            settings.listColumns.toggle(column)
        }
        let key = (sortPopup.selectedItem?.representedObject as? String).flatMap(SortKey.init(rawValue:)) ?? .name
        settings.setSort(key, ascending: orderPopup.indexOfSelectedItem != 1)
        settings.grouping = (groupPopup.selectedItem?.representedObject as? String).flatMap(Grouping.init(rawValue:)) ?? .none
        settings.iconSize = iconSlider.doubleValue.rounded()
        if let size = textSizePopup.selectedItem?.tag {
            settings.textSize = size
        }
        settings.showsPreview = previewCheck.state == .on
    }

    // MARK: - 동작

    @objc private func controlChanged(_ sender: Any?) {
        onUserChange?()
    }

    @objc private func useAsDefaults() {
        onUseAsDefaults?()
    }

    @objc private func resetFolder() {
        onResetFolder?()
    }
}
