import Foundation

/// 문맥 메뉴와 파일 메뉴의 시스템 연동 부분(다음으로 열기·공유·태그·iCloud·꺼내기)을 어떻게 채울지.
///
/// - 다음으로 열기·공유·태그는 대상 항목이 있을 때만 쓸 수 있다(빈 곳을 눌렀으면 꺼진다).
/// - "지금 다운로드"는 자리 표시자만 있는 iCloud 항목이 하나라도 있으면, "다운로드 항목 제거"는 내려받아진
///   iCloud 항목이 하나라도 있으면 보인다(Finder처럼 해당될 때만). iCloud 항목이 아니면 둘 다 없다.
/// - "꺼내기"는 꺼낼 볼륨이 있을 때만 보이고 제목에 볼륨 이름이 들어간다.
public struct FileMenuPlan: Equatable {
    public var hasItems: Bool
    public var showsDownload: Bool
    public var showsEvict: Bool
    /// "꺼내기" 항목의 제목. nil이면 항목을 넣지 않는다.
    public var ejectTitle: String?

    public init(itemCount: Int, cloud: [CloudSyncInfo], ejectVolumes: [VolumeInfo]) {
        hasItems = itemCount > 0
        showsDownload = hasItems && cloud.contains(where: \.canDownload)
        showsEvict = hasItems && cloud.contains(where: \.canEvict)
        ejectTitle = ejectVolumes.isEmpty ? nil : VolumeEjectTarget.menuTitle(for: ejectVolumes)
    }

    /// 다음으로 열기·공유·태그를 켤지.
    public var enablesItemCommands: Bool { hasItems }

    public var showsCloudSection: Bool { showsDownload || showsEvict }
}
