import AppKit

/// "검색" 탭: 색인 상태, 볼륨 색인 켜기(외장·네트워크), 제외 폴더, 색인 다시 만들기.
final class SearchSettingsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let search: SearchSettingsControlling
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let externalCheckbox = NSButton(checkboxWithTitle: "외장 볼륨 색인", target: nil, action: nil)
    private let networkCheckbox = NSButton(checkboxWithTitle: "네트워크 볼륨 색인", target: nil, action: nil)
    private let volumesLabel = SettingsUI.note("")
    private let tableView = NSTableView()
    private let removeButton = ToolbarButton(symbol: "minus", label: "선택한 폴더 제외 해제")
    private let emptyNote = SettingsUI.note("제외한 폴더가 없습니다.")
    private var folders: [URL] = []

    init(search: SearchSettingsControlling) {
        self.search = search
        super.init(nibName: nil, bundle: nil)
        title = "검색"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 뷰 구성

    override func loadView() {
        statusLabel.preferredMaxLayoutWidth = SettingsUI.sectionWidth
        volumesLabel.preferredMaxLayoutWidth = SettingsUI.sectionWidth
        let rebuild = NSButton(title: "색인 다시 만들기", target: self, action: #selector(rebuildIndex(_:)))
        rebuild.bezelStyle = .rounded
        let statusRow = SettingsUI.row(SettingsUI.heading("색인 상태"), trailing: rebuild)
        let index = SettingsUI.section([statusRow, statusLabel, volumesLabel, makeVolumeSection()], spacing: 5)
        index.setCustomSpacing(14, after: volumesLabel)

        let add = ToolbarButton(symbol: "plus", label: "제외할 폴더 추가")
        add.target = self
        add.action = #selector(addFolder(_:))
        removeButton.target = self
        removeButton.action = #selector(removeSelected(_:))
        let buttons = NSStackView(views: [add, removeButton])
        buttons.spacing = 2
        let heading = SettingsUI.row(SettingsUI.heading("색인에서 제외할 폴더"), trailing: buttons)
        let note = SettingsUI.note("여기에 추가한 폴더와 그 안의 파일은 퀵서치 결과에 나오지 않습니다.")
        let excluded = SettingsUI.section([heading, note, makeFolderList()], spacing: 4)
        excluded.setCustomSpacing(10, after: note)
        let stack = NSStackView(views: [index, excluded])
        stack.orientation = .vertical
        stack.spacing = 12
        view = SettingsUI.container(stack, width: 520)
        preferredContentSize = view.fittingSize

        search.onIndexStatusChange = { [weak self] in
            DispatchQueue.main.async { self?.refreshStatus() }
        }
    }

    private func makeFolderList() -> NSView {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("folder"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .inset
        tableView.backgroundColor = Theme.content
        tableView.rowHeight = 24
        tableView.dataSource = self
        tableView.delegate = self
        tableView.allowsEmptySelection = true
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = Theme.content
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 9
        scroll.layer?.masksToBounds = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        emptyNote.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(scroll)
        container.addSubview(emptyNote)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scroll.widthAnchor.constraint(equalToConstant: SettingsUI.sectionWidth),
            scroll.heightAnchor.constraint(equalToConstant: 138),
            emptyNote.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyNote.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        return container
    }

    /// 볼륨 종류별 색인 설정과 설명.
    private func makeVolumeSection() -> NSView {
        for checkbox in [externalCheckbox, networkCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(volumeToggleChanged(_:))
        }
        let externalNote = Self.indented(SettingsUI.note(
            "USB·외장 디스크처럼 시동 디스크가 아닌 볼륨을 연결하면 색인합니다. Time Machine 백업 디스크는 색인하지 않습니다."))
        let networkNote = Self.indented(SettingsUI.note(
            "다른 컴퓨터에서 바꾼 내용은 다시 연결할 때 반영됩니다. 연결이 느리면 색인도 오래 걸립니다."))
        let stack = NSStackView(views: [externalCheckbox, externalNote, networkCheckbox, networkNote])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.setCustomSpacing(10, after: externalNote)
        return stack
    }

    /// 체크 상자 제목 줄에 맞춰 들여 쓴다.
    private static func indented(_ label: NSTextField) -> NSView {
        label.preferredMaxLayoutWidth = SettingsUI.sectionWidth - 20
        let stack = NSStackView(views: [label])
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        return stack
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        externalCheckbox.state = search.indexesExternalVolumes ? .on : .off
        networkCheckbox.state = search.indexesNetworkVolumes ? .on : .off
        refreshStatus()
        reloadFolders()
    }

    // MARK: - 표시

    private func refreshStatus() {
        statusLabel.stringValue = search.indexStatusText
        volumesLabel.stringValue = "색인한 볼륨: " + (search.indexedVolumesText ?? "없음")
    }

    private func reloadFolders() {
        folders = search.excludedFolders
        emptyNote.isHidden = !folders.isEmpty
        tableView.reloadData()
        removeButton.isEnabled = tableView.selectedRow >= 0
    }

    func numberOfRows(in tableView: NSTableView) -> Int { folders.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ThemedTableRowView(table: tableView)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("folderCell")
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? makeCell(id)
        let folder = folders[row]
        cell.textField?.stringValue = (folder.path as NSString).abbreviatingWithTildeInPath
        cell.imageView?.image = FolderDisplayCache.shared.icon(for: folder)
        cell.toolTip = folder.path
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let icon = NSImageView()
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingMiddle
        for subview in [icon, text] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(subview)
        }
        cell.imageView = icon
        cell.textField = text
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        removeButton.isEnabled = tableView.selectedRow >= 0
    }

    // MARK: - 동작

    @objc private func volumeToggleChanged(_ sender: NSButton) {
        if sender === externalCheckbox {
            search.indexesExternalVolumes = sender.state == .on
        } else {
            search.indexesNetworkVolumes = sender.state == .on
        }
        refreshStatus()
    }

    @objc private func rebuildIndex(_ sender: Any?) {
        search.rebuildIndex()
        refreshStatus()
    }

    @objc private func addFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "제외"
        panel.message = "색인에서 뺄 폴더를 고르세요."
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            panel.urls.forEach { self.search.addExcludedFolder($0) }
            self.reloadFolders()
        }
    }

    @objc private func removeSelected(_ sender: Any?) {
        let rows = tableView.selectedRowIndexes
        for row in rows.reversed() where folders.indices.contains(row) {
            search.removeExcludedFolder(folders[row])
        }
        reloadFolders()
    }
}
