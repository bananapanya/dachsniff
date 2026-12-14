import AppKit
import DachsniffCore

/// 컨텍스트 메뉴·파일 메뉴에 넣는 태그 부분: 색 점 7개 줄과 "태그…".
///
/// ```swift
/// menu.addItem(.separator())
/// TagMenuSection.makeItems(for: selectedURLs).forEach(menu.addItem)
/// ```
/// 점을 누르면 선택 항목 전체에 그 색 태그를 붙이거나(모두 가졌으면) 떼고 메뉴를 닫는다.
/// 바뀐 뒤에는 `TagCenter.didChangeNotification`이 온다.
enum TagMenuSection {
    /// - Parameters:
    ///   - urls: 대상 항목. 비었으면 빈 배열을 돌려준다.
    ///   - decorations: 목록이 이미 읽어 둔 항목별 장식. 있으면 점의 체크 상태를 바로 그리고,
    ///     없으면 메뉴가 열린 뒤 백그라운드에서 읽어 채운다.
    ///   - center: 태그를 읽고 쓰는 곳. nil이면 `TagCenter.shared`.
    static func makeItems(
        for urls: [URL],
        decorations: ItemDecorationController? = nil,
        center: TagCenter? = nil
    ) -> [NSMenuItem] {
        guard !urls.isEmpty else { return [] }
        let center = center ?? .shared

        let row = TagColorRowView(urls: urls, center: center)
        if let selection = decorations?.cachedTagSelection(for: urls) {
            row.selection = selection
        } else {
            row.loadSelection()
        }
        let rowItem = NSMenuItem()
        rowItem.view = row

        let action = TagMenuAction(urls: urls, center: center)
        let editItem = NSMenuItem(title: "태그…", action: #selector(TagMenuAction.openEditor(_:)), keyEquivalent: "")
        // target은 약한 참조라 representedObject로 수명을 붙잡아 둔다.
        editItem.target = action
        editItem.representedObject = action
        return [rowItem, editItem]
    }
}

/// "태그…" 항목의 동작.
private final class TagMenuAction: NSObject {
    private let urls: [URL]
    private let center: TagCenter

    init(urls: [URL], center: TagCenter) {
        self.urls = urls
        self.center = center
    }

    @objc func openEditor(_ sender: Any?) {
        TagEditorPresenter.shared.show(for: urls, center: center)
    }
}

/// 메뉴 안의 색 점 줄. 마우스를 올린 점의 이름을 오른쪽에 보여준다.
final class TagColorRowView: NSView {
    var selection = TagSelection([]) {
        didSet { needsDisplay = true }
    }

    private let urls: [URL]
    private let center: TagCenter
    private let tags = StandardTags.all
    private var pendingTag: FinderTag?
    private var hoveredIndex: Int? {
        didSet { if hoveredIndex != oldValue { needsDisplay = true } }
    }

    private static let diameter: CGFloat = 15
    private static let spacing: CGFloat = 6
    private static let leading: CGFloat = 20
    private static let height: CGFloat = 26

    init(urls: [URL], center: TagCenter) {
        self.urls = urls
        self.center = center
        let width = Self.leading + CGFloat(StandardTags.all.count) * (Self.diameter + Self.spacing) + 90
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("태그 색")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func loadSelection() {
        // 읽기가 끝나기 전에 눌러도 이미 붙은 태그를 다시 추가하지 않도록, 메뉴가 닫혀도 클릭을 처리한다.
        center.loadSelection(urls) { [self] result in
            selection = result
            if let pendingTag { center.toggle(pendingTag, on: urls, current: result.state(of: pendingTag)) }
        }
    }

    override var isFlipped: Bool { true }

    // MARK: - 마우스

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        hoveredIndex = index(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }

    override func mouseUp(with event: NSEvent) {
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        toggle(tags[index])
        enclosingMenuItem?.menu?.cancelTracking()
    }

    func toggle(_ tag: FinderTag) {
        if selection.isEmpty { pendingTag = tag }
        else { center.toggle(tag, on: urls, current: selection.state(of: tag)) }
    }

    private func index(at point: NSPoint) -> Int? {
        tags.indices.first { dotRect($0).insetBy(dx: -Self.spacing / 2, dy: -4).contains(point) }
    }

    private func dotRect(_ index: Int) -> NSRect {
        NSRect(x: Self.leading + CGFloat(index) * (Self.diameter + Self.spacing),
               y: (bounds.height - Self.diameter) / 2, width: Self.diameter, height: Self.diameter)
    }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
        for (index, tag) in tags.enumerated() {
            drawDot(tag, state: selection.state(of: tag), hovered: index == hoveredIndex, in: dotRect(index))
        }
        if let hoveredIndex {
            drawHint(for: tags[hoveredIndex])
        }
    }

    private func drawDot(_ tag: FinderTag, state: TagSelectionState, hovered: Bool, in rect: NSRect) {
        guard let color = tag.color.nsColor else { return }
        if hovered {
            let halo = NSBezierPath(ovalIn: rect.insetBy(dx: -2.5, dy: -2.5))
            NSColor.labelColor.withAlphaComponent(0.25).setFill()
            halo.fill()
        }
        let path = NSBezierPath(ovalIn: rect)
        color.setFill()
        path.fill()
        (color.shadow(withLevel: 0.2) ?? color).setStroke()
        path.lineWidth = 0.5
        path.stroke()

        let symbol: String?
        switch state {
        case .all: symbol = "checkmark"
        case .mixed: symbol = "minus"
        case .none: symbol = hovered ? "plus" : nil
        }
        guard let symbol else { return }
        let configuration = NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let size = image.size
        image.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                              width: size.width, height: size.height).integral)
    }

    private func drawHint(for tag: FinderTag) {
        let removing = !selection.state(of: tag).togglingAdds
        let text = "“\(tag.name)” \(removing ? "제거" : "추가")"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let x = dotRect(tags.count - 1).maxX + 10
        let size = string.size()
        string.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
    }
}
