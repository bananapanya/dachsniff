import AppKit
import DachsniffCore

/// 경로 자동완성 후보 목록. 입력 필드 아래에 뜨는 작은 창이며 키 포커스를 가져가지 않는다
/// (키 입력은 계속 입력 필드가 받고, `PathCompletionController`가 위/아래/Tab을 이 목록에 반영한다).
final class PathCompletionPopup: NSObject {
    /// 후보를 클릭했을 때.
    var onChoose: ((Int) -> Void)?

    static let rowHeight: CGFloat = 26
    static let cornerRadius: CGFloat = 13
    private static let padding: CGFloat = 6
    static let maxVisibleRows = 10

    private(set) var candidates: [PathCompletion.Candidate] = []
    private lazy var panel = makePanel()
    private let tableView = PathCompletionTableView()

    var isVisible: Bool { panel.isVisible }
    /// 팝업 창(스냅샷과 테스트용).
    var window: NSWindow { panel }

    /// `anchor` 아래에 후보를 보여 준다. `highlighted`는 강조할 행.
    func show(_ candidates: [PathCompletion.Candidate], highlighted: Int?, below anchor: NSView) {
        guard let parent = anchor.window else { return }
        guard !candidates.isEmpty else { return hide() }
        let anchorRect = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let center = NSPoint(x: anchorRect.midX, y: anchorRect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? parent.screen
        let frame = Self.frame(for: candidates.count, anchor: anchorRect, screen: screen)
        // 첫 후보를 불러오기 전에 지연 생성되는 창과 표의 데이터 소스를 연결한다.
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if candidates != self.candidates {
            self.candidates = candidates
            tableView.reloadData()
        }
        if let highlighted, candidates.indices.contains(highlighted) {
            tableView.selectRowIndexes(IndexSet(integer: highlighted), byExtendingSelection: false)
            tableView.scrollRowToVisible(highlighted)
        } else {
            tableView.deselectAll(nil)
            tableView.scrollRowToVisible(0)
        }

        if panel.parent == nil {
            parent.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    func hide() {
        guard panel.isVisible || panel.parent != nil else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    // MARK: - 구성

    /// 창을 화면 아래나 오른쪽에 붙여 둬도 후보가 화면 밖으로 잘리지 않게 한다.
    private static func frame(for count: Int, anchor: NSRect, screen: NSScreen?) -> NSRect {
        let height = CGFloat(min(count, maxVisibleRows)) * rowHeight + padding * 2
        let width = max(anchor.width, 280)
        let gap: CGFloat = 5
        var rect = NSRect(x: anchor.minX, y: anchor.minY - height - gap, width: width, height: height)
        guard let screen else { return rect }
        let visible = screen.visibleFrame.insetBy(dx: padding, dy: padding)
        rect.size.width = min(width, visible.width)
        rect.origin.x = max(visible.minX, min(rect.minX, visible.maxX - rect.width))
        if rect.minY < visible.minY && anchor.maxY + gap + height <= visible.maxY {
            rect.origin.y = anchor.maxY + gap
        }
        rect.origin.y = max(visible.minY, min(rect.minY, visible.maxY - height))
        return rect
    }

    private func makePanel() -> NSPanel {
        let panel = PathCompletionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 100),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false

        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 280, height: 100))
        background.material = .menu
        background.state = .active
        Theme.roundContent(background)
        background.layer?.cornerRadius = Self.cornerRadius
        let tint = GlassTintView(base: Theme.surface)
        tint.frame = background.bounds
        tint.autoresizingMask = [.width, .height]
        background.addSubview(tint)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("candidate"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.rowHeight = Self.rowHeight
        tableView.intercellSpacing = .zero
        tableView.refusesFirstResponder = true
        tableView.setAccessibilityLabel("경로 자동완성")
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(clicked)

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.frame = background.bounds.insetBy(dx: Self.padding, dy: Self.padding)
        scrollView.autoresizingMask = [.width, .height]
        background.addSubview(scrollView)
        panel.contentView = background
        return panel
    }

    @objc private func clicked() {
        let row = tableView.clickedRow
        guard candidates.indices.contains(row) else { return }
        onChoose?(row)
    }
}

// MARK: - NSTableViewDataSource, NSTableViewDelegate

extension PathCompletionPopup: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        candidates.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard candidates.indices.contains(row) else { return nil }
        let cell = tableView.makeView(withIdentifier: ColumnCellView.identifier, owner: self) as? ColumnCellView
            ?? ColumnCellView(frame: .zero)
        let candidate = candidates[row]
        cell.configure(
            name: candidate.name, icon: FilePreviewImages.icon(for: candidate.url),
            isFolder: false, isDimmed: false, font: .systemFont(ofSize: NSFont.systemFontSize))
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        EmphasizedRowView()
    }
}

/// 키 창이 될 수 없는 팝업(입력 필드의 포커스를 지키기 위해).
private final class PathCompletionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 키 창이 아니어도 첫 클릭을 받는다.
private final class PathCompletionTableView: NSTableView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 팝업 창은 키 창이 아니지만 메뉴처럼 강조색의 둥근 선택으로 그린다.
private final class EmphasizedRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        Theme.selection.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}
