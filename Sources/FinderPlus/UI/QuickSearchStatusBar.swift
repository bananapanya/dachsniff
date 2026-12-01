import AppKit
import FinderPlusCore

/// 퀵서치 창 아래의 상태 줄: 색인 상태, 훑는 중인 볼륨, 결과 수와 검색 시간, 권한이 없어 건너뛴 폴더가 있으면 전체 디스크 접근 권한 안내.
final class QuickSearchStatusBar: NSView {
    /// 시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한.
    static let fullDiskAccessSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )!

    private let indexLabel = NSTextField(labelWithString: "")
    /// 볼륨 루트를 훑는 동안만 보인다. 예: "USB 색인 중 · 항목 12,345".
    private let volumeLabel = NSTextField(labelWithString: "")
    private let resultLabel = NSTextField(labelWithString: "")
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton(title: "전체 디스크 접근 권한…", target: nil, action: nil)
    private let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 표시

    /// - Parameter volumeName: 볼륨 루트 경로의 표시 이름(`SearchIndexService.volumeDisplayName`).
    func show(_ status: SearchIndexService.Status, volumeName: (String) -> String = IndexStatusText.volumeName(ofPath:)) {
        indexLabel.stringValue = indexText(status)
        let volumes = IndexStatusText.scanningVolumes(status, name: volumeName)
        volumeLabel.stringValue = volumes ?? ""
        volumeLabel.isHidden = volumes == nil
        volumeLabel.toolTip = IndexStatusText.indexedVolumes(status, name: volumeName).map { "색인한 볼륨: \($0)" }
        let denied = status.permissionDeniedCount
        permissionLabel.isHidden = denied == 0
        permissionButton.isHidden = denied == 0
        permissionLabel.stringValue = "읽지 못한 폴더 \(format(denied))개"
        let samples = status.deniedPaths.prefix(5).joined(separator: "\n")
        permissionLabel.toolTip = samples.isEmpty ? nil : "권한이 없어 색인하지 못한 폴더:\n\(samples)"
    }

    /// 결과 수와 마지막 검색 시간. `page`가 nil이면(검색어 없음) 비운다.
    func show(totalCount: Int?, elapsed: TimeInterval?) {
        guard let totalCount else {
            resultLabel.stringValue = ""
            return
        }
        var text = "결과 \(format(totalCount))개"
        if let elapsed {
            let ms = elapsed * 1000
            text += ms < 1 ? " · 1 ms 미만" : " · \(Int(ms.rounded())) ms"
        }
        resultLabel.stringValue = text
    }

    /// 화면에 보이는 문장(스냅샷 확인용).
    var summary: String {
        var parts = [indexLabel.stringValue, volumeLabel.isHidden ? "" : volumeLabel.stringValue, resultLabel.stringValue]
        if !permissionLabel.isHidden { parts.append(permissionLabel.stringValue + " / " + permissionButton.title) }
        return parts.filter { !$0.isEmpty }.joined(separator: " | ")
    }

    func indexText(_ status: SearchIndexService.Status) -> String {
        switch status.state {
        case .idle: return "색인 준비 중"
        case .loading: return "색인 불러오는 중…"
        case .building(let progress): return "색인 중… \(format(progress.entries))개"
        case .catchingUp: return "변경 사항 반영 중… \(format(status.entryCount))개 항목"
        case .ready: return "준비됨 \(format(status.entryCount))개 항목"
        case .stopped: return "색인 멈춤"
        }
    }

    private func format(_ number: Int) -> String {
        numberFormatter.string(from: NSNumber(value: number)) ?? String(number)
    }

    // MARK: - 구성

    private func setUp() {
        for label in [indexLabel, volumeLabel, resultLabel, permissionLabel] {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        permissionLabel.textColor = .systemOrange
        permissionButton.controlSize = .small
        permissionButton.bezelStyle = .rounded
        permissionButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        permissionButton.target = self
        permissionButton.action = #selector(openFullDiskAccessSettings(_:))
        permissionButton.toolTip = "시스템 설정에서 FinderPlus에 전체 디스크 접근 권한을 주면 모든 폴더를 찾을 수 있습니다."
        permissionLabel.isHidden = true
        permissionButton.isHidden = true
        volumeLabel.isHidden = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let stack = NSStackView(views: [indexLabel, volumeLabel, resultLabel, spacer, permissionLabel, permissionButton])
        stack.orientation = .horizontal
        stack.spacing = 12
        stack.setCustomSpacing(6, after: permissionLabel)
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 6, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    @objc private func openFullDiskAccessSettings(_ sender: Any?) {
        NSWorkspace.shared.open(Self.fullDiskAccessSettingsURL)
    }
}
