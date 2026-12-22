import AppKit
import DachsniffCore

enum BrowserShortcut {
    case recents, network, trash, smart(SmartFolder)

    var title: String {
        switch self {
        case .recents: return "최근 사용 항목"
        case .network: return "네트워크"
        case .trash: return "휴지통"
        case .smart(let folder): return folder.name
        }
    }

    var symbol: String {
        switch self {
        case .recents: return "clock"
        case .network: return "network"
        case .trash: return "trash"
        case .smart: return "folder.badge.gearshape"
        }
    }
}

extension BrowserViewController {
    @objc func showRecents(_ sender: Any?) { openShortcut(.recents) }
    @objc func showTrash(_ sender: Any?) { openShortcut(.trash) }
    @objc func showNetwork(_ sender: Any?) { openShortcut(.network) }

    func openShortcut(_ shortcut: BrowserShortcut) {
        if case .smart(let folder) = shortcut { return openSmartFolder(folder) }
        guard let window = view.window, window.attachedSheet == nil else { return }
        BrowserCollectionPanel(shortcut, browser: self).show(in: window)
    }
}

/// 휴지통·최근 항목·서버는 실제 디렉터리와 달리 허용한 동작만 제공한다.
@MainActor
final class BrowserCollectionPanel: NSObject, NSTableViewDelegate, NSTableViewDataSource {
    enum Destination {
        case file(URL), folder(URL), server(String), trash(TrashEntry)
    }

    struct Row {
        let name: String
        let detail: String
        let destination: Destination
    }

    weak var browser: BrowserViewController?
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 670, height: 430),
                        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    let status = NSTextField(labelWithString: "")
    let table = NSTableView()
    let shortcut: BrowserShortcut
    let buttons = NSStackView()
    var rows: [Row] = []
    var discovery: ShareDiscovery?
    var trashObservation: Observation?
    var generation = 0
    var onSelection: (() -> Void)?
    var onClose: (() -> Void)?

    init(_ shortcut: BrowserShortcut, browser: BrowserViewController) {
        self.shortcut = shortcut
        self.browser = browser
        super.init()
    }

    func show(in parent: NSWindow) {
        panel.minSize = NSSize(width: 650, height: 350)
        panel.backgroundColor = Theme.surface
        panel.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: shortcut.title)
        heading.font = .boldSystemFont(ofSize: 16)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = table
        table.backgroundColor = Theme.content
        table.rowHeight = 25
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        for (id, title, width) in [("name", "이름", 220), ("detail", "위치", 390)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = CGFloat(width)
            table.addTableColumn(column)
        }
        buttons.orientation = .horizontal
        buttons.distribution = .fill
        let stack = NSStackView(views: [heading, scroll, status, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let content = panel.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            status.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        switch shortcut {
        case .trash: configureTrash()
        case .recents:
            add("기록 지우기", #selector(clearHistory))
            showHistory()
        case .network: configureNetwork()
        case .smart: return
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        buttons.addArrangedSubview(spacer)
        add("닫기", #selector(closePanel)).keyEquivalent = "\u{1b}"
        if case .trash = shortcut {
            table.doubleAction = nil
        } else {
            let open = add("열기", #selector(openSelected))
            open.keyEquivalent = "\r"
            onSelection = { [weak self] in open.isEnabled = (self?.table.selectedRow ?? -1) >= 0 }
            onSelection?()
        }
        parent.beginSheet(panel) { [self] _ in
            discovery?.stop()
            trashObservation?.cancel()
            onClose?()
        }
        panel.makeFirstResponder(table)
    }

    @discardableResult
    func add(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        buttons.addArrangedSubview(button)
        return button
    }

    func display(_ items: [Row], message: String) {
        table.deselectAll(nil)
        rows = items
        table.reloadData()
        status.stringValue = message
        status.toolTip = message
        onSelection?()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = rows[row]
        let text = tableColumn?.identifier.rawValue == "name" ? item.name : item.detail
        let cell = tableView.makeView(withIdentifier: Self.cellID, owner: self) as? NSTableCellView ?? Self.makeCell()
        cell.textField?.stringValue = text
        cell.textField?.toolTip = text
        return cell
    }

    private static let cellID = NSUserInterfaceItemIdentifier("BrowserCollectionCell")

    /// 글자만 돌려주면 행 위쪽에 붙어 선택 바탕의 가운데에서 벗어난다.
    private static func makeCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = cellID
        let field = NSTextField(labelWithString: "")
        field.lineBreakMode = .byTruncatingMiddle
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        cell.textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { onSelection?() }

    @objc func closePanel() { panel.sheetParent?.endSheet(panel) }

    @objc private func openSelected() {
        guard rows.indices.contains(table.selectedRow) else { return }
        let target = rows[table.selectedRow].destination
        onClose = { [weak browser] in
            switch target {
            case .file(let url): browser?.launcher.open(url)
            case .folder(let url): browser?.navigate(to: url)
            case .server(let address):
                NSApp.sendAction(#selector(AppDelegate.connectToServer(_:)), to: NSApp.delegate, from: address)
            case .trash: break
            }
        }
        closePanel()
    }

    @objc private func clearHistory() {
        BrowserLibrary.shared.clearRecent()
        showHistory()
    }

    private func showHistory() {
        let library = BrowserLibrary.shared
        let folders = library.recent(.folders).map { Row(name: $0.lastPathComponent, detail: "폴더 · " + $0.path, destination: .folder($0)) }
        let files = library.recent(.files).map { Row(name: $0.lastPathComponent, detail: "파일 · " + $0.path, destination: .file($0)) }
        display(files + folders, message: "최근 파일 \(files.count)개  ·  방문한 폴더 \(folders.count)개")
    }
}
