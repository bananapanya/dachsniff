import AppKit
import DachsniffCore

/// 용량 변화 창의 추이: 고른 폴더(또는 전체)의 크기가 기록한 날마다 얼마였는지. 언제부터 커졌는지 본다.
///
/// 오른쪽 위에는 비교한 날과 지금의 크기를, 그래프에 마우스를 올리면 가장 가까운 기록의 날짜와 크기를 적는다.
/// 기록을 누르면 그날과 비교한다.
final class FolderSizeTrendView: NSView {
    struct Content: Equatable {
        /// 폴더 이름이나 "전체".
        let name: String
        /// 고른 폴더의 추이인지. 전체로 돌아가는 단추를 보인다.
        var isFolder = false
        /// 점이 둘 이상이어야 한다.
        let trend: FolderSizeTrend
        /// 표에서 지금과 비교한 날.
        let comparedDay: CalendarDay?
        let today: CalendarDay
    }

    static let height: CGFloat = 136

    /// "전체 보기"를 눌렀을 때.
    var onShowEverything: (() -> Void)?

    let everythingButton = NSButton(title: "전체 보기", target: nil, action: nil)
    let title = SettingsUI.heading("")
    let readout = NSTextField(labelWithString: "")
    let plot = FolderSizeTrendPlot()
    private(set) var content: Content?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ content: Content) {
        guard content != self.content else { return }
        self.content = content
        title.stringValue = content.name + " 크기 추이"
        title.toolTip = title.stringValue
        everythingButton.isHidden = !content.isFolder
        plot.show(content.trend, comparedDay: content.comparedDay)
        plot.setAccessibilityLabel(title.stringValue)
        plot.setAccessibilityValue(FolderSizeHistoryText.trendSummary(content.trend, today: content.today))
        showReadout()
    }

    private func showReadout() {
        guard let content, let last = content.trend.points.last else { return }
        if let hovered = plot.hovered {
            readout.stringValue = FolderSizeHistoryText.point(
                hovered, after: content.trend.previous(of: hovered), today: content.today)
            readout.textColor = .labelColor
        } else {
            let past = content.comparedDay.flatMap(content.trend.point(on:))
            readout.stringValue = FolderSizeHistoryText.trend(from: past, to: last, today: content.today)
            readout.textColor = .secondaryLabelColor
        }
    }

    private func setUp() {
        readout.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        plot.onHover = { [weak self] in self?.showReadout() }
        // 좁으면 이름을 줄이고 날짜와 크기는 남긴다.
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        readout.setContentHuggingPriority(.required, for: .horizontal)
        everythingButton.bezelStyle = .rounded
        everythingButton.controlSize = .small
        everythingButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        everythingButton.toolTip = "선택을 해제하고 전체 크기 추이를 봅니다 (Esc)"
        everythingButton.target = self
        everythingButton.action = #selector(showEverything(_:))
        plot.toolTip = "클릭하면 그날의 기록과 비교합니다."
        let heading = NSStackView(views: [title, everythingButton])
        heading.spacing = 8
        for view in [heading, readout, plot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            heading.leadingAnchor.constraint(equalTo: leadingAnchor),
            heading.topAnchor.constraint(equalTo: topAnchor),
            // 단추가 나타나도 그래프가 움직이지 않게 한다.
            heading.heightAnchor.constraint(equalToConstant: 20),
            readout.leadingAnchor.constraint(greaterThanOrEqualTo: heading.trailingAnchor, constant: 12),
            readout.trailingAnchor.constraint(equalTo: trailingAnchor),
            readout.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            plot.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 4),
            plot.leadingAnchor.constraint(equalTo: leadingAnchor),
            plot.trailingAnchor.constraint(equalTo: trailingAnchor),
            plot.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @objc private func showEverything(_ sender: Any?) { onShowEverything?() }
}
