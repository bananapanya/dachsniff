import AppKit
import FinderPlusCore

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

    /// 지금 행 수에 맞는 내용 높이.
    var preferredHeight: CGFloat {
        guard rowCount > 0 else { return Self.emptyHeight }
        return CGFloat(min(rowCount, Self.maxVisibleRows)) * OperationRowView.height
    }

    func apply(_ models: [OperationRowModel]) {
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

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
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
