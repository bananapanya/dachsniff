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
    private let volumeDebouncer = Debouncer(delay: 0.12)
    private var volumeFolder: URL?
    private var reading: Set<URL> = []
    private var needsRefresh = false
    /// 백그라운드에서 실행한다. 스냅샷에서는 응답이 늦은 볼륨을 흉내 낸다.
    var volumeReader: (URL) -> String = { url in
        let fresh = URL(fileURLWithPath: url.path, isDirectory: true)
        let values = try? fresh.resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeAvailableCapacityForImportantUsageKey])
        return BrowserStatusText.volume(
            name: values?.volumeLocalizedName, availableBytes: values?.volumeAvailableCapacityForImportantUsage)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for label in [itemsLabel, volumeLabel] {
            label.textColor = .secondaryLabelColor
            label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            label.allowsExpansionToolTips = true
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        itemsLabel.lineBreakMode = .byTruncatingMiddle
        volumeLabel.lineBreakMode = .byTruncatingTail
        volumeLabel.alignment = .right
        itemsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        volumeLabel.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        NSLayoutConstraint.activate([
            itemsLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            itemsLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            itemsLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            volumeLabel.leadingAnchor.constraint(greaterThanOrEqualTo: itemsLabel.trailingAnchor, constant: 12),
            volumeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            volumeLabel.firstBaselineAnchor.constraint(equalTo: itemsLabel.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    /// 오른쪽 문구(볼륨·남은 공간).
    var volumeText: String { volumeLabel.stringValue }

    /// `url`이 있는 볼륨의 이름과 남은 공간을 백그라운드에서 읽어 오른쪽에 쓴다(볼륨 속성 읽기는 멈출 수 있다).
    func loadVolume(for url: URL) {
        if volumeFolder != url {
            volumeFolder = url
            volumeLabel.stringValue = ""
            needsRefresh = false
        }
        // 폴더를 연 직후의 색인·파일 변경 알림과 연속 탐색은 마지막 위치만 읽는다.
        volumeDebouncer.schedule { [weak self] in self?.readVolume(url) }
    }

    private func readVolume(_ url: URL) {
        guard volumeFolder == url else { return }
        // 응답이 늦은 폴더에는 작업을 쌓지 않고, 읽는 동안 바뀐 용량은 마지막에 한 번 더 읽는다.
        guard reading.insert(url).inserted else {
            needsRefresh = true
            return
        }
        let reader = volumeReader
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let text = reader(url)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading.remove(url)
                guard self.volumeFolder == url else { return }
                self.volumeLabel.stringValue = text
                if self.needsRefresh {
                    self.needsRefresh = false
                    self.loadVolume(for: url)
                }
            }
        }
    }
}
