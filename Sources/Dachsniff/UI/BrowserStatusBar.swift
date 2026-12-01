import AppKit
import DachsniffCore

/// 탐색 화면 맨 아래 줄. 왼쪽은 항목 수·선택·크기(`BrowserStatusText.items`), 오른쪽은 볼륨 이름과 남은 공간.
/// 좁아지면 오른쪽부터 줄인다.
final class BrowserStatusBar: NSView {
    /// 왼쪽 문구. 오류 알림(폴더를 읽지 못함 등)도 여기에 쓴다.
    let itemsLabel = NSTextField(labelWithString: "")
    private let volumeLabel = NSTextField(labelWithString: "")
    /// 지금 폴더 전체의 크기(색인으로 센 값). 모르거나 목록 보기가 아니면 nil.
    var folderBytes: Int64?
    /// 볼륨 읽기 요청 번호. 늦게 온 옛 폴더의 결과를 버린다.
    private var volumeGeneration = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for label in [itemsLabel, volumeLabel] {
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        itemsLabel.lineBreakMode = .byTruncatingMiddle
        volumeLabel.lineBreakMode = .byTruncatingTail
        volumeLabel.alignment = .right
        itemsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        volumeLabel.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        NSLayoutConstraint.activate([
            itemsLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            itemsLabel.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            itemsLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            volumeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: itemsLabel.trailingAnchor, constant: 12),
            volumeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            volumeLabel.firstBaselineAnchor.constraint(equalTo: itemsLabel.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    /// 위쪽 경계선. 바탕은 칸 바탕(`Theme.surface`)이 비친다.
    override func draw(_ dirtyRect: NSRect) {
        Theme.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    /// 오른쪽 문구(볼륨·남은 공간).
    var volumeText: String { volumeLabel.stringValue }

    /// `url`이 있는 볼륨의 이름과 남은 공간을 백그라운드에서 읽어 오른쪽에 쓴다(볼륨 속성 읽기는 멈출 수 있다).
    func loadVolume(for url: URL) {
        volumeGeneration += 1
        let generation = volumeGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let values = try? url.resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeAvailableCapacityForImportantUsageKey])
            let text = BrowserStatusText.volume(
                name: values?.volumeLocalizedName, availableBytes: values?.volumeAvailableCapacityForImportantUsage)
            DispatchQueue.main.async {
                guard let self, self.volumeGeneration == generation else { return }
                self.volumeLabel.stringValue = text
            }
        }
    }
}
