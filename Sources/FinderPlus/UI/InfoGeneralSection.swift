import AppKit
import FinderPlusCore

/// 정보 창의 "일반" 구역: 종류, 크기, 위치, 날짜, iCloud 상태, 잠금·숨김.
final class InfoGeneralSection: NSStackView {
    enum CloudAction {
        case download, evict
    }

    var onLockedChange: ((Bool) -> Void)?
    var onHiddenChange: ((Bool) -> Void)?
    var onCloudAction: ((CloudAction) -> Void)?

    private let kindField = InfoForm.value()
    private let sizeField = InfoForm.value()
    private let locationField = InfoForm.value()
    private let createdField = InfoForm.value()
    private let modifiedField = InfoForm.value()
    private let openedField = InfoForm.value()
    private let cloudBadge = CloudStatusBadgeView()
    private let cloudField = InfoForm.value()
    private let cloudButton = NSButton(title: "", target: nil, action: nil)
    private lazy var cloudRow = NSStackView(views: [cloudBadge, cloudField])
    private lazy var lockedBox = InfoForm.checkbox("잠금", target: self, action: #selector(lockedClicked))
    private lazy var hiddenBox = InfoForm.checkbox("숨김", target: self, action: #selector(hiddenClicked))
    private var grid: NSGridView!
    private var cloudInfo = CloudSyncInfo.notInCloud

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6

        cloudBadge.showsCurrentState = true
        cloudBadge.translatesAutoresizingMaskIntoConstraints = false
        cloudBadge.widthAnchor.constraint(equalToConstant: 16).isActive = true
        cloudField.preferredMaxLayoutWidth = InfoForm.valueWidth - 20
        cloudRow.spacing = 4
        cloudRow.alignment = .firstBaseline
        cloudButton.controlSize = .small
        cloudButton.font = InfoForm.font
        cloudButton.bezelStyle = .rounded
        cloudButton.target = self
        cloudButton.action = #selector(cloudClicked)

        let checkboxes = NSStackView(views: [lockedBox, hiddenBox])
        checkboxes.spacing = 12
        grid = InfoForm.grid([
            ("종류:", kindField), ("크기:", sizeField), ("위치:", locationField),
            ("생성일:", createdField), ("수정일:", modifiedField), ("최근 사용일:", openedField),
            ("iCloud:", cloudRow), ("", cloudButton), ("", checkboxes),
        ])
        addArrangedSubview(grid)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func update(_ info: FileInfo, cloud: CloudSyncInfo) {
        kindField.stringValue = info.kind.isEmpty ? InfoForm.placeholder : info.kind
        locationField.stringValue = (info.parentPath as NSString).abbreviatingWithTildeInPath
        locationField.toolTip = info.parentPath
        createdField.stringValue = InfoForm.date(info.createdAt)
        modifiedField.stringValue = InfoForm.date(info.modifiedAt)
        openedField.stringValue = InfoForm.date(info.lastOpenedAt)
        lockedBox.state = info.isLocked ? .on : .off
        hiddenBox.state = info.isHidden ? .on : .off
        // 이름이 "."로 시작하면 플래그와 무관하게 숨겨지므로 바꿀 수 없다.
        hiddenBox.isEnabled = !info.fileName.hasPrefix(".")
        updateCloud(cloud)
    }

    func updateSize(_ text: String) {
        sizeField.stringValue = text
    }

    private func updateCloud(_ cloud: CloudSyncInfo) {
        cloudInfo = cloud
        let text = InfoText.cloudDescription(cloud)
        cloudBadge.info = cloud
        cloudField.stringValue = text ?? ""
        grid.row(at: 6).isHidden = text == nil
        if cloud.canDownload {
            cloudButton.title = "다운로드"
        } else if cloud.canEvict {
            cloudButton.title = "다운로드한 항목 제거"
        }
        grid.row(at: 7).isHidden = !(cloud.canDownload || cloud.canEvict)
    }

    // MARK: - 동작

    @objc private func lockedClicked() {
        onLockedChange?(lockedBox.state == .on)
    }

    @objc private func hiddenClicked() {
        onHiddenChange?(hiddenBox.state == .on)
    }

    @objc private func cloudClicked() {
        if cloudInfo.canDownload {
            onCloudAction?(.download)
        } else if cloudInfo.canEvict {
            onCloudAction?(.evict)
        }
    }
}
