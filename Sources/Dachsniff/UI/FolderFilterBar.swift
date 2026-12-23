import AppKit
import DachsniffCore

/// 정렬 전 목록은 원래 보기가 계속 소유한다. 필터는 열려 있을 때만 일치 항목을 들고 있다.
@MainActor
protocol FolderFilterHost: AnyObject {
    var filterBar: FolderFilterBar? { get set }
    var isRenaming: Bool { get }
    var filterSource: [FileItem] { get }
    var orderedSource: [FileItem]? { get }
    func redrawFilter()
}

@MainActor
final class FolderFilterBar: NSStackView, NSSearchFieldDelegate {
    private weak var host: FolderFilterHost?
    private let field = LiveSearchField()
    private let count = NSTextField(labelWithString: "")
    /// 그룹이 없는 화면에서는 기존 정렬 순서를 공유해 입력할 때마다 다시 정렬하지 않는다.
    private var orderedSource: [FileItem]?
    private var worker: Task<Void, Never>?
    private var revision = 0
    private var focusAfterUpdate = false
    private var deferredForRename = false
    private var lastText = ""
    var initialSelection: [URL] = []
    private(set) var matches: [FileItem]?
    var onClose: (() -> Void)?
    var onUpdate: (() -> Void)?
    var onEnter: (() -> Void)?

    init(host: FolderFilterHost) {
        self.host = host
        orderedSource = host.orderedSource
        super.init(frame: .zero)
        host.filterBar = self
        orientation = .horizontal
        spacing = 8
        edgeInsets = .init(top: 5, left: 8, bottom: 5, right: 8)
        let title = NSTextField(labelWithString: "현재 폴더")
        title.font = .systemFont(ofSize: 11, weight: .medium)
        title.textColor = .secondaryLabelColor
        field.placeholderString = "이름 또는 한글 초성 입력"
        field.setAccessibilityLabel("현재 폴더 필터")
        field.delegate = self
        field.target = self
        field.action = #selector(textChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        count.stringValue = "\(BrowserStatusText.count(host.filterSource.count))개"
        let close = NSButton(title: "닫기", target: self, action: #selector(closeFilter))
        close.controlSize = .small
        close.toolTip = "필터 닫기 (Esc)"
        [title, field, count, close].forEach(addArrangedSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    deinit { worker?.cancel() }

    func focus() {
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func stop() {
        worker?.cancel()
        revision += 1
        if matches != nil {
            matches = nil
            host?.redrawFilter()
        }
        host?.filterBar = nil
        host = nil
        removeFromSuperview()
    }

    @objc private func closeFilter() { onClose?() }
    @objc private func textChanged() { update(text: field.stringValue) }

    func update(text: String) {
        guard lastText != text else { return }
        lastText = text
        if field.stringValue != text { field.stringValue = text }
        focusAfterUpdate = false
        schedule()
    }

    func invalidateOrder() { orderedSource = nil }

    var orderedSections: [ItemSection]? {
        guard let orderedSource else { return nil }
        let displayed = matches ?? orderedSource
        return displayed.isEmpty ? [] : [ItemSection(id: "all", title: "", items: displayed)]
    }

    /// 목록을 새로 받거나 검색어가 바뀌면 진행 중인 계산을 버린다. 입력과 파일 변경이 겹쳐도 마지막 결과만 표시한다.
    func refresh() {
        invalidateOrder()
        schedule()
    }

    func resumeAfterRename() {
        if deferredForRename { schedule() }
    }

    private func schedule() {
        guard let host else { return }
        deferredForRename = false
        worker?.cancel()
        revision += 1
        let version = revision
        let query = FolderNameFilter(lastText)
        let source = orderedSource ?? host.filterSource
        guard !query.isEmpty else {
            publish(nil, version: version)
            return
        }
        count.stringValue = "필터링 중…"
        worker = Task.detached(priority: .userInitiated) { [weak self] in
            do { try await Task.sleep(nanoseconds: 65_000_000) } catch { return }
            guard let result = query.filter(source, isCancelled: { Task.isCancelled }), !Task.isCancelled else { return }
            await self?.publish(result, version: version)
        }
    }

    private func publish(_ items: [FileItem]?, version: Int) {
        guard version == revision, let host else { return }
        worker = nil
        if host.isRenaming {
            deferredForRename = true
            return
        }
        let total = host.filterSource.count
        let redraw = matches != nil || items != nil
        matches = items
        count.stringValue = items.map { "\(BrowserStatusText.count($0.count)) / \(BrowserStatusText.count(total))" } ?? "\(BrowserStatusText.count(total))개"
        if redraw { host.redrawFilter() }
        onUpdate?()
        if focusAfterUpdate {
            focusAfterUpdate = false
            onEnter?()
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)):
            // 검색 필드의 액션보다 Return이 먼저 올 수 있으므로 편집기의 최종 문자열로 맞춘다.
            update(text: textView.string)
            if worker == nil { onEnter?() } else { focusAfterUpdate = true }
        default: return false
        }
        return true
    }
}
