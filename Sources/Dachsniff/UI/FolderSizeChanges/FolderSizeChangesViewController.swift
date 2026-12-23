import AppKit
import DachsniffCore

/// 용량 변화 창의 내용. 무엇을 보일지는 `FolderSizeChangesModel`이 정한다.
///
/// 위에는 고른 날보다 전체가 얼마나 변했는지, 가운데에는 변한 폴더의 표(없으면 안내), 그 아래에는 고른 폴더(없으면
/// 전체)의 추이, 맨 아래에는 하루 한 번 기록할지와 여는 단추를 둔다.
final class FolderSizeChangesViewController: NSViewController {
    var onSelectDay: ((FolderSizeHistoryStore.Entry) -> Void)?
    var onSetRecording: ((Bool) -> Void)?
    var onOpenFolder: ((URL) -> Void)?
    var onReveal: ((URL) -> Void)?
    /// 지금 크기를 다시 센다.
    var onRefresh: (() -> Void)?

    let table = FolderSizeChangesTable()
    let trend = FolderSizeTrendView()
    private let headline = SettingsUI.heading("")
    private let detail = SettingsUI.note("")
    let dayPopup = NSPopUpButton()
    private lazy var header = NSStackView(views: [])
    let messageTitle = SettingsUI.heading("")
    let messageText = NSTextField(wrappingLabelWithString: "")
    let startButton = NSButton(title: "기록 시작", target: nil, action: nil)
    private lazy var message = NSStackView(views: [messageTitle, messageText, startButton])
    let recordingCheckbox = NSButton(checkboxWithTitle: "하루에 한 번 기록", target: nil, action: nil)
    /// 비교는 되지만 오늘 기록을 저장하지 못했을 때.
    let recordingError = NSTextField(labelWithString: "")
    let revealButton = NSButton(title: "상위 폴더에서 보기", target: nil, action: nil)
    let openButton = NSButton(title: "열기", target: nil, action: nil)
    private lazy var footer = NSStackView(views: [])
    private var entries: [FolderSizeHistoryStore.Entry] = []
    private var content: FolderSizeChangesContent?

    // MARK: - 표시

    func show(_ content: FolderSizeChangesContent) {
        _ = view
        self.content = content
        var report: FolderSizeChangeReport?
        if case .changes(let changes) = content.state { report = changes }
        header.isHidden = report == nil
        table.isHidden = report?.rows.isEmpty != false
        message.isHidden = !table.isHidden
        startButton.isHidden = content.state != .off
        footer.isHidden = content.state == .off
        revealButton.isHidden = table.isHidden
        openButton.isHidden = table.isHidden
        recordingCheckbox.state = content.isRecording ? .on : .off
        recordingError.isHidden = report == nil || content.saveError == nil
        recordingError.stringValue = "오늘 기록하지 못했습니다. " + (content.saveError ?? "")
        recordingError.toolTip = content.saveError

        let texts = Self.message(for: content.state)
        messageTitle.stringValue = texts.title
        messageText.stringValue = texts.text
        if let report, let selected = content.selected { show(report, since: selected, in: content) }
        table.show(report?.rows ?? [])
        updateButtons()
        showTrend()
        // 표가 나타나면 바로 화살표 키로 고를 수 있게 한다.
        if !table.isHidden, let window = view.window, window.firstResponder === window {
            window.makeFirstResponder(table.tableView)
        }
    }

    private func show(
        _ report: FolderSizeChangeReport, since selected: FolderSizeHistoryStore.Entry, in content: FolderSizeChangesContent
    ) {
        headline.stringValue = FolderSizeHistoryText.headline(
            totalChange: report.totalChange, since: selected.day, today: content.today)
        let available = FolderSizeHistoryText.available(past: report.pastAvailableBytes, current: report.currentAvailableBytes)
        let other = report.rows.isEmpty || abs(report.otherChange) < FolderSizeSample.minimumSize
            ? nil : "목록에 없는 작은 변화 " + FolderSizeHistoryText.change(report.otherChange)
        detail.stringValue = [available, other].compactMap { $0 }.joined(separator: " · ")

        entries = content.entries
        let titles = entries.map { FolderSizeHistoryText.day($0.day, today: content.today) }
        if dayPopup.itemTitles != titles {
            dayPopup.removeAllItems()
            dayPopup.addItems(withTitles: titles)
        }
        entries.firstIndex(of: selected).map(dayPopup.selectItem(at:))
    }

    private static func message(for state: FolderSizeChangesContent.State) -> (title: String, text: String) {
        switch state {
        case .off:
            return ("어느 폴더가 커졌는지 날짜별로 비교합니다", """
                하루에 한 번 폴더의 경로와 크기를 기록해 두고 지금과 비교합니다.
                기록은 이 Mac에만 저장됩니다.

                기록할 때와 이 창을 볼 때만 빠른 검색 색인을 켭니다.
                색인이 없으면 먼저 디스크 전체를 읽으므로 몇 분 걸릴 수 있습니다.
                """)
        case .preparing(let progress):
            return ("폴더 크기를 확인하는 중입니다", progress)
        case .firstDay:
            return ("오늘 크기를 기록했습니다", "내일부터 어느 폴더가 얼마나 변했는지 볼 수 있습니다.")
        case .incomparable:
            return ("이전 기록과 비교할 수 없습니다", """
                제외 폴더나 전체 디스크 접근 권한이 바뀌어 기록하는 범위가 달라졌습니다.
                오늘 새로 기록했으므로 내일부터 다시 비교할 수 있습니다.
                """)
        case .failed(let reason):
            return ("오늘 크기를 기록하지 못했습니다", reason + "\n한 시간 안에 다시 시도합니다.")
        case .changes:
            return ("크게 변한 폴더가 없습니다", "\(BrowserStatusText.bytes(FolderSizeChangeReport.minimumChange)) 이상 변한 폴더만 표시합니다.")
        }
    }

    private func updateButtons() {
        let exists = table.selectedRow.map(FolderSizeChangesTable.exists) == true
        revealButton.isEnabled = exists
        openButton.isEnabled = exists
    }

    /// 고른 줄의 추이를 보인다. 아직 읽지 못했으면 전체의 것을 보이고, 선을 그을 만큼 기록이 없으면 숨긴다.
    private func showTrend() {
        guard let content, case .changes = content.state else {
            trend.isHidden = true
            return
        }
        let row = table.selectedRow.flatMap { content.trends[$0.trendSubject] == nil ? nil : $0 }
        guard let points = content.trends[row?.trendSubject ?? .everything], points.points.count > 1 else {
            trend.isHidden = true
            return
        }
        trend.show(.init(
            name: row.map(FolderSizeChangesTable.name) ?? "전체", isFolder: row != nil, trend: points,
            comparedDay: content.selected?.day, today: content.today))
        guard trend.isHidden else { return }
        // 그래프가 나타나며 표가 줄어도 고른 줄은 계속 보이게 한다.
        let selected = table.tableView.selectedRow
        let isSelectionVisible = selected >= 0 && table.tableView.visibleRect.intersects(table.tableView.rect(ofRow: selected))
        trend.isHidden = false
        guard isSelectionVisible else { return }
        view.layoutSubtreeIfNeeded()
        table.tableView.scrollRowToVisible(selected)
    }

    // MARK: - 동작

    @objc private func openSelected(_ sender: Any?) {
        table.selectedRow.map(open)
    }

    @objc private func revealSelected(_ sender: Any?) {
        table.selectedRow.map(reveal)
    }

    @objc private func startRecording(_ sender: Any?) {
        onSetRecording?(true)
    }

    @objc private func changeRecording(_ sender: Any?) {
        onSetRecording?(recordingCheckbox.state == .on)
    }

    @objc private func changeDay(_ sender: Any?) {
        guard entries.indices.contains(dayPopup.indexOfSelectedItem) else { return }
        onSelectDay?(entries[dayPopup.indexOfSelectedItem])
    }

    /// 그래프에서 누른 날과 비교한다. 오늘은 비교할 기록이 아니다.
    private func compare(with day: CalendarDay) {
        guard day != content?.selected?.day, let entry = entries.first(where: { $0.day == day }) else { return }
        onSelectDay?(entry)
    }

    // MARK: - 구성

    override func loadView() {
        view = PanelBackground(frame: NSRect(origin: .zero, size: FolderSizeChangesWindowController.defaultSize))
        connect()

        headline.font = .systemFont(ofSize: 15, weight: .semibold)
        recordingError.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        recordingError.textColor = .systemRed
        for label in [headline, detail, recordingError] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let texts = NSStackView(views: [headline, detail])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 4
        header.setViews([texts], in: .leading)
        header.setViews([dayPopup], in: .trailing)
        footer.setViews([recordingCheckbox, recordingError], in: .leading)
        footer.setViews([revealButton, openButton], in: .trailing)

        message.orientation = .vertical
        message.spacing = 8
        message.setCustomSpacing(16, after: messageText)
        messageText.alignment = .center
        messageText.textColor = .secondaryLabelColor
        messageText.preferredMaxLayoutWidth = 500

        let body = NSView()
        let stack = NSStackView(views: [header, body, trend, footer])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 0, bottom: 14, right: 0)
        for view in [table, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        body.setContentHuggingPriority(.init(1), for: .vertical)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
            body.widthAnchor.constraint(equalTo: stack.widthAnchor),
            trend.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
            table.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            table.topAnchor.constraint(equalTo: body.topAnchor),
            table.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            message.centerXAnchor.constraint(equalTo: body.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: body.centerYAnchor),
        ])
    }

    private func connect() {
        for (button, action) in [
            (startButton, #selector(startRecording(_:))), (recordingCheckbox, #selector(changeRecording(_:))),
            (revealButton, #selector(revealSelected(_:))), (openButton, #selector(openSelected(_:))),
            (dayPopup, #selector(changeDay(_:))),
        ] as [(NSButton, Selector)] {
            button.target = self
            button.action = action
        }
        startButton.keyEquivalent = "\r"
        openButton.keyEquivalent = "\r"
        revealButton.keyEquivalent = "\r"
        revealButton.keyEquivalentModifierMask = .command
        dayPopup.setAccessibilityLabel("비교할 기록")
        dayPopup.toolTip = "비교할 기록"
        table.onSelectionChange = { [weak self] in
            self?.updateButtons()
            self?.showTrend()
        }
        table.onOpen = { [weak self] in self?.openSelected(nil) }
        table.menuItems = { [weak self] in self?.contextMenuItems(for: $0) ?? [] }
        table.tableView.onKey = { [weak self] in self?.handleTableKey($0) ?? false }
        trend.onShowEverything = { [weak self] in self?.table.tableView.deselectAll(nil) }
        trend.plot.onPick = { [weak self] in self?.compare(with: $0.day) }
    }
}
