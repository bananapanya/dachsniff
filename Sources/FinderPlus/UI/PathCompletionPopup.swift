import AppKit
import FinderPlusCore

/// 경로 자동완성 후보 목록. 입력 필드 아래에 뜨는 작은 창이며 키 포커스를 가져가지 않는다
/// (키 입력은 계속 입력 필드가 받고, `PathCompletionController`가 위/아래/Tab을 이 목록에 반영한다).
final class PathCompletionPopup: NSObject {
    /// 후보를 클릭했을 때.
    var onChoose: ((Int) -> Void)?

    static let rowHeight: CGFloat = 22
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

        let anchorRect = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let rows = CGFloat(min(candidates.count, Self.maxVisibleRows))
        let size = NSSize(width: max(anchorRect.width, 280), height: rows * Self.rowHeight + 10)
        panel.setFrame(NSRect(x: anchorRect.minX, y: anchorRect.minY - size.height - 3, width: size.width, height: size.height), display: true)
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
        background.wantsLayer = true
        background.layer?.cornerRadius = 7
        background.layer?.masksToBounds = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("candidate"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.rowHeight = Self.rowHeight
        tableView.intercellSpacing = .zero
        tableView.refusesFirstResponder = true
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
        scrollView.contentInsets = NSEdgeInsets(top: 5, left: 0, bottom: 5, right: 0)
        scrollView.automaticallyAdjustsContentInsets = false
        // 선택 모양이 창 모서리에 닿지 않게 좌우를 띄운다.
        scrollView.frame = background.bounds.insetBy(dx: 5, dy: 0)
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
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
    }
}
