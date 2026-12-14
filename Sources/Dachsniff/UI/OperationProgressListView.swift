import AppKit
import DachsniffCore

/// 진행률 창 안의 행 목록. 모델 배열만 받아 그리므로 큐 없이도 쓸 수 있다.
/// 행이 `maxVisibleRows`개를 넘으면 스크롤된다.
final class OperationProgressListView: NSView {
    static let width: CGFloat = 440
    static let maxVisibleRows = 6
    private static let emptyHeight: CGFloat = 64

    /// 행의 취소 버튼. 인자는 `OperationRowModel.id`.
    var onCancel: ((AnyHashable) -> Void)?
    /// 행의 일시 정지/재개 버튼. 두 번째 인자는 눌렀을 때 이미 정지돼 있었는지.
    var onTogglePause: ((AnyHashable, _ wasPaused: Bool) -> Void)?
    var onPauseTransfers: (() -> Void)?
    var onResumeTransfers: (() -> Void)?

    private let controls = NSView()
    private let summary = NSTextField(labelWithString: "")
    private let pauseTransfers = NSButton(title: "모두 일시 정지", target: nil, action: nil)
    private let resumeTransfers = NSButton(title: "모두 재개", target: nil, action: nil)
    private var scrollTop: NSLayoutConstraint!
    private let scrollView = NSScrollView()
    private let stack = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: "진행 중인 작업이 없습니다")
    private var rowViews: [AnyHashable: OperationRowView] = [:]
    private var order: [AnyHashable] = []
    private(set) var rowCount = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
        apply([])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        Theme.surface.setFill()
        dirtyRect.fill()
    }

    /// 지금 행 수에 맞는 내용 높이.
    var preferredHeight: CGFloat {
        guard rowCount > 0 else { return Self.emptyHeight }
        return CGFloat(min(rowCount, Self.maxVisibleRows)) * OperationRowView.height + scrollTop.constant
    }

    func apply(_ models: [OperationRowModel]) {
        let transfers = models.filter(\.isTransfer)
        controls.isHidden = transfers.count < 2
        scrollTop.constant = controls.isHidden ? 0 : 40
        let paused = transfers.filter(\.isPaused).count
        summary.stringValue = "전송 \(transfers.count)개" + (paused > 0 ? " · 일시 정지 \(paused)개" : "")
        pauseTransfers.isEnabled = transfers.contains { $0.canTogglePause && !$0.isPaused }
        resumeTransfers.isEnabled = paused > 0
        rowCount = models.count
        let ids = models.map(\.id)
        var live: [AnyHashable: OperationRowView] = [:]
        for model in models {
            let row = rowViews[model.id] ?? makeRow(for: model.id)
            row.apply(model)
            live[model.id] = row
        }
        rowViews = live

        // 목록이 달라졌을 때만 다시 쌓는다(막대 애니메이션을 유지하려고).
        if ids != order {
            order = ids
            let views = ids.compactMap { live[$0] }
            stack.setViews(views, in: .top)
            // 세로 스택은 행을 늘려 주지 않는다. 행 너비를 스택에 맞춘다.
            views.forEach { $0.pinWidth(to: stack) }
        }
        for (index, id) in ids.enumerated() {
            live[id]?.showsSeparator = index < ids.count - 1
        }
        emptyLabel.isHidden = !models.isEmpty
    }

    // MARK: - 구성

    @objc private func pauseAllClicked() { onPauseTransfers?() }
    @objc private func resumeAllClicked() { onResumeTransfers?() }

    private func setUpControls() {
        controls.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controls)
        summary.font = .systemFont(ofSize: 12, weight: .medium)
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for button in [pauseTransfers, resumeTransfers] {
            button.target = self
            button.controlSize = .small
            button.bezelStyle = .rounded
        }
        pauseTransfers.action = #selector(pauseAllClicked)
        resumeTransfers.action = #selector(resumeAllClicked)
        pauseTransfers.toolTip = "실행 중이거나 대기 중인 복사·이동·복제를 일시 정지합니다."
        resumeTransfers.toolTip = "일시 정지한 전송을 대기 순서에 따라 재개합니다."
        for view in [summary, pauseTransfers, resumeTransfers] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            controls.addSubview(view)
            view.centerYAnchor.constraint(equalTo: controls.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: topAnchor),
            controls.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            controls.heightAnchor.constraint(equalToConstant: 40),
            summary.leadingAnchor.constraint(equalTo: controls.leadingAnchor),
            summary.trailingAnchor.constraint(lessThanOrEqualTo: pauseTransfers.leadingAnchor, constant: -8),
            pauseTransfers.trailingAnchor.constraint(equalTo: resumeTransfers.leadingAnchor, constant: -6),
            resumeTransfers.trailingAnchor.constraint(equalTo: controls.trailingAnchor),
        ])
    }

    private func makeRow(for id: AnyHashable) -> OperationRowView {
        let row = OperationRowView()
        row.onCancel = { [weak self] in self?.onCancel?(id) }
        row.onTogglePause = { [weak self, weak row] in
            guard let row else { return }
            self?.onTogglePause?(id, row.isPaused)
        }
        return row
    }

    private func setUp() {
        setUpControls()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = stack
        addSubview(scrollView)

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        scrollTop = scrollView.topAnchor.constraint(equalTo: topAnchor)
        NSLayoutConstraint.activate([
            scrollTop,
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}
