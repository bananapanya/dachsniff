import AppKit
import FinderPlusCore

/// "서버에 연결" 대화상자의 내용: 주소 입력, 최근 서버 목록, 연결 상태, 취소·연결 버튼.
/// 창(시트)에 넣는 일은 `ConnectToServerPanelController`가 한다.
@MainActor
final class ConnectToServerViewController: NSViewController {
    /// 볼륨이 마운트됐을 때(탐색 화면이 이동할 URL). `onFinish`보다 먼저 불린다.
    var onMounted: ((URL) -> Void)?
    /// 대화상자를 닫아야 할 때(취소, 성공).
    var onFinish: (() -> Void)?

    let recents: RecentServersStore
    let connector: ServerConnector

    let addressField = NSTextField()
    let tableView = NSTableView()
    let emptyLabel = NSTextField(labelWithString: "최근에 연결한 서버가 없습니다.")
    let removeButton = NSButton(title: "삭제", target: nil, action: nil)
    let clearButton = NSButton(title: "모두 지우기", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let cancelButton = NSButton(title: "취소", target: nil, action: nil)
    private let connectButton = NSButton(title: "연결", target: nil, action: nil)
    private var recentsObservation: Observation?
    private(set) var isBusy = false

    init(recents: RecentServersStore, connector: ServerConnector) {
        self.recents = recents
        self.connector = connector
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 쓰지 않는다")
    }

    // MARK: - 화면

    override func loadView() {
        let root = NSView()
        let stack = NSStackView(views: [
            label("서버 주소:"), configuredAddressField(),
            label("최근 서버:"), recentsList(), recentsButtons(),
            statusRow(), buttonRow(),
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(16, after: addressField)
        stack.setCustomSpacing(14, after: recentsButtonsRow)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        var constraints = [
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            root.widthAnchor.constraint(equalToConstant: 440),
        ]
        // 가로로 꽉 차야 하는 줄들.
        for row in [addressField, listContainer, recentsButtonsRow, statusRowView, buttonRowView] {
            constraints.append(row.widthAnchor.constraint(equalTo: stack.widthAnchor))
        }
        NSLayoutConstraint.activate(constraints)
        view = root
        view.setAccessibilityLabel("서버에 연결")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        recentsObservation = recents.observe { [weak self] _ in self?.recentsChanged() }
        recentsChanged()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(addressField)
    }

    // MARK: - 동작

    /// 주소를 검증하고 연결한다. 주소가 올바르지 않으면 상태 줄에 이유를 보인다.
    func connect() {
        guard !isBusy else { return }
        let address: ServerAddress
        do {
            address = try ServerAddress(parsing: addressField.stringValue)
        } catch {
            showError((error as? ServerAddress.ParseError)?.message ?? "올바른 서버 주소가 아닙니다.")
            return
        }
        setBusy(true, message: "\"\(address.host)\"에 연결하는 중…")
        connector.connect(to: address) { [weak self] result in
            self?.finished(result, address: address)
        }
    }

    /// 입력란에 주소를 채운다(최근 서버 선택, 확인용).
    func fill(_ text: String) {
        addressField.stringValue = text
        clearStatus()
    }

    @objc private func connectClicked(_ sender: Any?) {
        connect()
    }

    @objc private func cancelClicked(_ sender: Any?) {
        connector.cancel()
        onFinish?()
    }

    private func finished(_ result: ServerConnectionResult, address: ServerAddress) {
        switch result {
        case .mounted(let url):
            recents.record(address)
            onMounted?(url)
            onFinish?()
        case .launched:
            recents.record(address)
            onFinish?()
        case .failed(let message):
            setBusy(false)
            showError(message)
        }
    }

    // MARK: - 상태 줄

    func showError(_ message: String) {
        statusLabel.stringValue = message
        statusLabel.textColor = .systemRed
    }

    private func clearStatus() {
        statusLabel.stringValue = ""
    }

    func setBusy(_ busy: Bool, message: String = "") {
        isBusy = busy
        addressField.isEnabled = !busy
        tableView.isEnabled = !busy
        connectButton.isEnabled = !busy
        removeButton.isEnabled = !busy && tableView.selectedRow >= 0
        clearButton.isEnabled = !busy && !recents.items.isEmpty
        statusLabel.stringValue = message
        statusLabel.textColor = .secondaryLabelColor
        busy ? spinner.startAnimation(nil) : spinner.stopAnimation(nil)
        spinner.isHidden = !busy
    }

    // MARK: - 부품

    private func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    private func configuredAddressField() -> NSTextField {
        addressField.placeholderString = "smb://server/공유폴더"
        addressField.target = self
        addressField.action = #selector(connectClicked(_:))
        addressField.delegate = self
        addressField.setAccessibilityLabel("서버 주소")
        return addressField
    }

    private lazy var listContainer: NSView = {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        configureTable()
        scroll.documentView = tableView
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scroll)
        container.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            container.heightAnchor.constraint(equalToConstant: 128),
            emptyLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }()

    private func recentsList() -> NSView { listContainer }

    private lazy var recentsButtonsRow: NSView = {
        removeButton.target = self
        removeButton.action = #selector(removeSelectedRecent(_:))
        clearButton.target = self
        clearButton.action = #selector(clearRecents(_:))
        for button in [removeButton, clearButton] { button.controlSize = .small; button.bezelStyle = .rounded }
        let row = NSStackView(views: [removeButton, clearButton])
        row.spacing = 8
        return row
    }()

    private func recentsButtons() -> NSView { recentsButtonsRow }

    private lazy var statusRowView: NSView = {
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isHidden = true
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.preferredMaxLayoutWidth = 380
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let row = NSStackView(views: [spinner, statusLabel])
        row.alignment = .top
        row.spacing = 6
        return row
    }()

    private func statusRow() -> NSView { statusRowView }

    private lazy var buttonRowView: NSView = {
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked(_:))
        cancelButton.keyEquivalent = "\u{1b}"
        connectButton.target = self
        connectButton.action = #selector(connectClicked(_:))
        connectButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [spacer, cancelButton, connectButton])
        row.spacing = 12
        return row
    }()

    private func buttonRow() -> NSView { buttonRowView }
}

// MARK: - 입력 변화

extension ConnectToServerViewController: NSTextFieldDelegate {
    /// 입력을 고치기 시작하면 이전 오류를 지운다.
    func controlTextDidChange(_ obj: Notification) {
        if !isBusy { clearStatus() }
    }
}
