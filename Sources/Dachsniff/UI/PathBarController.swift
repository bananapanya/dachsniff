import AppKit
import DachsniffCore

/// 경로 바. 평소에는 브레드크럼, 편집 시에는 텍스트 입력으로 전환한다.
/// 입력하는 동안 경로 자동완성(`PathCompletionController`) 목록을 경로 바 아래에 띄운다(Tab 채우기, ↑↓ 고르기,
/// Return 이동, Esc 목록 닫기 → 한 번 더 Esc 편집 취소).
///
/// 디스크가 늦게 답해도 화면을 멈추지 않는다. `NSPathControl.url`은 메인 스레드에서 경로를 여러 번 읽으므로 곧바로 답하는
/// 폴더에만 쓰고, 아니면 이름으로 항목을 직접 만든다. 입력한 경로는 백그라운드에서 확인한다.
final class PathBarController: NSViewController {
    /// 브레드크럼의 구성 요소를 클릭했을 때.
    var onSelect: ((URL) -> Void)?
    /// 입력한 경로를 확정했을 때. 디스크에 있는 것을 확인한 뒤에 불린다.
    var onSubmit: ((PathResolver.Target) -> Void)?
    /// 입력한 경로를 열 수 없을 때. 편집은 이어진다.
    var onSubmitFailure: ((Error) -> Void)?
    /// Return/Esc로 편집을 끝냈을 때. 포커스를 되돌리는 용도.
    var onFinishEditing: (() -> Void)?

    private let pathControl = NSPathControl()
    private let overflowItem = NSPathControlItem()
    private var pathItems: [NSPathControlItem] = []
    /// `pathItems`와 같은 순서의 폴더. 직접 만든 항목은 스스로 URL을 갖지 못한다.
    private var itemFolders: [URL?] = []
    /// 직접 만든 항목의 이름과 아이콘이 읽히면 채운다.
    private var displayObservation: Observation?
    /// 곧바로 답하는 폴더인지(테스트가 바꾼다).
    var responds: (URL) -> Bool = FolderProbe.responds
    private var componentWidths: [CGFloat] = []
    private var hiddenCount = 0
    private let textField = NSTextField()
    private lazy var completion: PathCompletionController = {
        let completion = PathCompletionController(textField: textField)
        completion.anchorView = view
        return completion
    }()
    private var currentURL: URL?
    private(set) var isEditingPath = false
    /// 확인 중인 입력. 그 사이 입력이 바뀌거나 편집이 끝나면 결과를 버린다.
    private var submission = 0

    // MARK: - 외부 인터페이스

    func show(_ url: URL) {
        guard currentURL != url else { return }
        currentURL = url
        pathControl.toolTip = url.path
        displayObservation = nil
        if responds(url) {
            pathControl.url = url
            pathItems = pathControl.pathItems
            itemFolders = pathItems.map(\.url)
        } else {
            let root = ViewModeSwitch.columnRoot(for: url, home: FileManager.default.homeDirectoryForCurrentUser)
            itemFolders = ColumnChain.directories(from: root, to: url) ?? [url]
            pathItems = itemFolders.map { _ in NSPathControlItem() }
            displayObservation = FolderDisplayCache.shared.observe { [weak self] path in
                guard let self, self.itemFolders.contains(where: { $0.map { FolderDisplayCache.matches(path, $0) } == true }) else { return }
                self.describeItems()
            }
            describeItems()
        }
        styleItems()
    }

    /// 직접 만든 항목에 지금까지 읽힌 이름과 아이콘을 넣는다.
    private func describeItems() {
        for case let (item, folder?) in zip(pathItems, itemFolders) {
            item.title = FolderDisplayCache.shared.name(for: folder)
            item.image = FolderDisplayCache.shared.icon(for: folder)
        }
        pathControl.pathItems = pathItems
        styleItems()
    }

    private func styleItems() {
        hiddenCount = 0
        if let folder = pathItems.last {
            folder.attributedTitle = NSAttributedString(string: folder.title, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ])
        }
        // 이름을 다시 읽지 않고 AppKit이 만든 제목에 아이콘과 화살표 여백을 더한다.
        componentWidths = pathItems.map { ceil($0.attributedTitle.size().width) + 40 }
        if isViewLoaded { fitPathItems() }
    }

    func beginEditing() {
        guard !isEditingPath, let url = currentURL else { return }
        isEditingPath = true
        textField.stringValue = url.path
        setEditingVisible(true)
        view.window?.makeFirstResponder(textField)
    }

    /// 스냅샷 시나리오용: 경로 입력란과 자동완성(키 입력을 delegate와 같은 경로로 흉내 낸다).
    var inputField: NSTextField { textField }
    var completionController: PathCompletionController { completion }

    // MARK: - 뷰 구성

    override func loadView() {
        let background = PathBarBackgroundView()
        background.onClick = { [weak self] in
            self?.beginEditing()
        }
        view = background
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configurePathControl()
        configureTextField()
        layoutContents()
    }

    private func configurePathControl() {
        overflowItem.title = ""
        overflowItem.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "상위 경로")
        pathControl.pathStyle = .standard
        pathControl.backgroundColor = .clear
        pathControl.setAccessibilityLabel("현재 경로")
        pathControl.isEditable = false
        pathControl.target = self
        pathControl.action = #selector(pathItemClicked)
        pathControl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pathControl.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    }

    private func configureTextField() {
        textField.setAccessibilityLabel("경로 입력")
        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.usesSingleLineMode = true
        textField.lineBreakMode = .byTruncatingHead
        textField.cell?.isScrollable = true
        textField.delegate = self
        textField.isHidden = true
    }

    private func layoutContents() {
        let contents: [NSView] = [pathControl, textField]
        for content in contents {
            content.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(content)
        }
        NSLayoutConstraint.activate([
            pathControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 9),
            pathControl.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -9),
            pathControl.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            textField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            textField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            textField.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    // MARK: - 경로 표시

    override func viewDidLayout() {
        super.viewDidLayout()
        fitPathItems()
    }

    /// 긴 경로에서 중간 폴더들이 같은 아이콘으로만 보이지 않도록 앞부분을 한 메뉴로 접는다.
    /// 보이는 폴더는 원래 NSPathControlItem을 유지해 클릭과 드래그가 그대로 동작한다.
    private func fitPathItems() {
        guard !pathItems.isEmpty, view.bounds.width > 0 else { return }
        // 생략 표시와 현재 폴더조차 함께 들어가지 않으면 경로 전체를 기본 팝업 메뉴로 보여 준다.
        if view.bounds.width < 130 {
            if pathControl.pathStyle != .popUp {
                pathControl.pathItems = pathItems
                pathControl.pathStyle = .popUp
                hiddenCount = 0
            }
            return
        }
        if pathControl.pathStyle != .standard { pathControl.pathStyle = .standard }
        let width = view.bounds.width - 18
        var required = componentWidths.reduce(0, +)
        var count = 0
        if required > width {
            required += 36 // 생략 단추와 화살표
            while required > width && count < pathItems.count - 1 {
                required -= componentWidths[count]
                count += 1
            }
        }
        guard count != hiddenCount else { return }
        hiddenCount = count
        pathControl.pathItems = count == 0 ? pathItems : [overflowItem] + pathItems.dropFirst(count)
    }

    @objc private func pathItemClicked() {
        guard let item = pathControl.clickedPathItem else {
            beginEditing()
            return
        }
        if let url = folder(of: item) {
            onSelect?(url)
        } else if hiddenCount > 0 {
            showAncestorMenu()
        }
    }

    private func folder(of item: NSPathControlItem) -> URL? {
        item.url ?? pathItems.firstIndex { $0 === item }.flatMap { itemFolders[$0] }
    }

    /// 보이는 경로 항목의 폴더들, 상위부터(테스트용).
    var shownFolders: [URL?] { pathControl.pathItems.map(folder) }

    private func showAncestorMenu() {
        let menu = NSMenu(title: "상위 경로")
        for item in pathItems.prefix(hiddenCount).reversed() {
            guard let url = folder(of: item) else { continue }
            let entry = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
            entry.setAlwaysVisibleImage(item.image)
            entry.toolTip = url.path
            MenuItemClosureTarget.attach(to: entry) { [weak self] in self?.onSelect?(url) }
            menu.addItem(entry)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: pathControl.isFlipped ? pathControl.bounds.maxY + 6 : -6), in: pathControl)
    }

    // MARK: - 편집 흐름

    private func commit() {
        // 자동완성이 방금 넣은 글자는 아직 필드 편집기에만 있을 수 있다.
        let text = (textField.currentEditor() as? NSTextView)?.string ?? textField.stringValue
        submission += 1
        let current = submission
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try PathResolver().resolve(text) }
            DispatchQueue.main.async {
                guard let self, self.isEditingPath, self.submission == current else { return }
                switch result {
                case .success(let target):
                    self.onSubmit?(target)
                    self.finishEditing(restoreFocus: true)
                case .failure(let error):
                    NSSound.beep()
                    self.onSubmitFailure?(error)
                }
            }
        }
    }

    private func finishEditing(restoreFocus: Bool) {
        guard isEditingPath else { return }
        isEditingPath = false
        completion.endEditing()
        // 입력 필드를 숨기기 전에 포커스를 먼저 옮긴다.
        if restoreFocus {
            onFinishEditing?()
        }
        setEditingVisible(false)
    }

    private func setEditingVisible(_ editing: Bool) {
        (view as? PathBarBackgroundView)?.isEditing = editing
        textField.isHidden = !editing
        pathControl.isHidden = editing
    }
}

// MARK: - NSTextFieldDelegate

extension PathBarController: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        submission += 1
        completion.textDidChange()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // 자동완성이 먼저 받는다(Tab, ↑↓, 목록이 열린 동안의 Esc). Return은 강조된 후보를 넣은 뒤 아래에서 이동한다.
        if completion.handleCommand(commandSelector) { return true }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commit()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            finishEditing(restoreFocus: true)
            return true
        }
        return false
    }

    /// 다른 곳을 클릭해 포커스를 잃은 경우. 포커스는 건드리지 않고 표시만 되돌린다.
    func controlTextDidEndEditing(_ notification: Notification) {
        completion.endEditing()
        finishEditing(restoreFocus: false)
    }
}
