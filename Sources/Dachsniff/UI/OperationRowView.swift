import AppKit
import DachsniffCore

/// 진행률 창의 행 하나: 제목, 막대, 일시 정지·취소 버튼, 상세 두 줄.
/// 모델 값만으로 그려지므로 큐 없이도 만들 수 있다. 같은 행을 `apply`로 갱신해 막대 애니메이션이 끊기지 않게 한다.
final class OperationRowView: NSView {
    /// 모든 행이 같은 높이다(상세 두 줄 포함). 창 높이를 계산하는 데 쓴다.
    static let height: CGFloat = {
        let prototype = OperationRowView()
        prototype.apply(OperationRowModel(
            id: 0, title: "항목", state: .paused,
            progress: { var p = FileOperationProgress(); p.currentItem = URL(fileURLWithPath: "/a"); return p }()
        ))
        prototype.setFrameSize(NSSize(width: OperationProgressListView.width, height: 0))
        prototype.layoutSubtreeIfNeeded()
        return ceil(prototype.fittingSize.height)
    }()

    /// 일시 정지/재개 버튼을 눌렀다.
    var onTogglePause: (() -> Void)?
    var onCancel: (() -> Void)?

    /// 마지막으로 그린 모델이 일시 정지 상태였는지(버튼이 재개 모양인지).
    private(set) var isPaused = false

    private var widthConstraint: NSLayoutConstraint?
    private let titleLabel = NSTextField(labelWithString: "")
    /// 확정 막대와 불확정 막대를 따로 둔다. 한 막대로 모양을 바꾸면 돌던 막대가 다시 차오르지 않는 경우가 있다.
    private let bar = NSProgressIndicator()
    private let busyBar = NSProgressIndicator()
    private let pauseButton = NSButton()
    private let cancelButton = NSButton()
    private let detailLabel = NSTextField(labelWithString: "")
    private let itemLabel = NSTextField(labelWithString: "")
    private let separator = NSBox()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var showsSeparator: Bool {
        get { !separator.isHidden }
        set { separator.isHidden = !newValue }
    }

    /// 스택 안에서 스택의 너비를 따르게 한다. 여러 번 불러도 제약은 하나만 만든다.
    func pinWidth(to container: NSView) {
        guard widthConstraint == nil else { return }
        let constraint = widthAnchor.constraint(equalTo: container.widthAnchor)
        constraint.isActive = true
        widthConstraint = constraint
    }

    // MARK: - 갱신

    func apply(_ model: OperationRowModel) {
        isPaused = model.isPaused
        let held = model.state == .paused || model.state == .pending
        titleLabel.stringValue = held && model.isTransfer && model.title.hasSuffix(" 중")
            ? String(model.title.dropLast(2)) : model.title
        detailLabel.stringValue = model.detailText
        detailLabel.allowsExpansionToolTips = true
        itemLabel.stringValue = model.currentItemName ?? ""

        switch model.barMode {
        case .determinate(let fraction):
            busyBar.stopAnimation(nil)
            busyBar.isHidden = true
            bar.isHidden = false
            bar.doubleValue = fraction
        case .indeterminate(let isAnimating):
            bar.isHidden = true
            busyBar.isHidden = false
            if isAnimating { busyBar.startAnimation(nil) } else { busyBar.stopAnimation(nil) }
        }

        let pauseSymbol = model.isPaused ? "play.circle.fill" : "pause.circle.fill"
        let pauseHelp = model.isPaused ? "재개" : (model.state == .pending ? "시작 전 일시 정지" : "일시 정지")
        pauseButton.image = Self.symbol(pauseSymbol, description: pauseHelp)
        pauseButton.toolTip = pauseHelp
        pauseButton.setAccessibilityLabel(pauseHelp)
        pauseButton.isEnabled = model.canTogglePause
        cancelButton.isEnabled = model.canCancel
        if model.isTransfer {
            cancelButton.toolTip = "전송 취소 · 완료한 항목은 남고 복사 중인 임시 파일은 지워집니다."
        }
    }

    // MARK: - 구성

    private func setUp() {
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingTail
        itemLabel.font = .systemFont(ofSize: 11)
        itemLabel.textColor = .tertiaryLabelColor
        itemLabel.lineBreakMode = .byTruncatingMiddle

        for indicator in [bar, busyBar] {
            indicator.style = .bar
            indicator.minValue = 0
            indicator.maxValue = 1
        }
        bar.isIndeterminate = false
        busyBar.isIndeterminate = true
        busyBar.isHidden = true

        configure(pauseButton, action: #selector(pauseClicked))
        configure(cancelButton, action: #selector(cancelClicked))
        cancelButton.image = Self.symbol("xmark.circle.fill", description: "취소")
        cancelButton.toolTip = "취소"
        cancelButton.setAccessibilityLabel("취소")

        separator.boxType = .separator

        for view in [titleLabel, bar, busyBar, pauseButton, cancelButton, detailLabel, itemLabel, separator] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let margin: CGFloat = 14
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),

            cancelButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            cancelButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            cancelButton.widthAnchor.constraint(equalToConstant: 20),
            cancelButton.heightAnchor.constraint(equalToConstant: 20),
            pauseButton.trailingAnchor.constraint(equalTo: cancelButton.leadingAnchor, constant: -4),
            pauseButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            pauseButton.widthAnchor.constraint(equalToConstant: 20),
            pauseButton.heightAnchor.constraint(equalToConstant: 20),

            bar.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            bar.trailingAnchor.constraint(equalTo: pauseButton.leadingAnchor, constant: -10),
            busyBar.topAnchor.constraint(equalTo: bar.topAnchor),
            busyBar.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            busyBar.trailingAnchor.constraint(equalTo: bar.trailingAnchor),

            detailLabel.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 7),
            detailLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            detailLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            itemLabel.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 2),
            itemLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            itemLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            itemLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func configure(_ button: NSButton, action: Selector) {
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyUpOrDown
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = action
        button.refusesFirstResponder = true
    }

    private static func symbol(_ name: String, description: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        return image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 17, weight: .regular))
    }

    @objc private func pauseClicked() { onTogglePause?() }
    @objc private func cancelClicked() { onCancel?() }
}
