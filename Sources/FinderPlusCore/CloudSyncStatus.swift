import Foundation

/// iCloud 동기화 상태. 아이콘·툴팁 선택은 UI가 한다.
public enum CloudState: Equatable {
    /// iCloud Drive 항목이 아니다.
    case notInCloud
    /// 이 Mac에 내려받아져 있고 올릴 변경도 없다.
    case current
    /// 내려받는 중. `percent`는 0...100, 알 수 없으면 nil.
    case downloading(percent: Double?)
    /// 올리는 중이거나 올리기를 기다린다.
    case uploading(percent: Double?)
    /// 자리 표시자만 있다. 내려받아야 열 수 있다.
    case notDownloaded
    /// 동기화 오류. 시스템이 준 설명이 있으면 담긴다.
    case error(String?)
}

public struct CloudSyncInfo: Equatable {
    public let state: CloudState
    /// 다른 사람과 공유 중인지. 상태와 별개로 배지만 덧붙인다.
    public let isShared: Bool

    public init(state: CloudState, isShared: Bool = false) {
        self.state = state
        self.isShared = isShared
    }

    public static let notInCloud = CloudSyncInfo(state: .notInCloud)

    /// 이 Mac에서 내려받은 내용을 비울(제거) 수 있는지.
    public var canEvict: Bool {
        if case .current = state { return true }
        return false
    }

    public var canDownload: Bool {
        if case .notDownloaded = state { return true }
        return false
    }
}

/// URL 리소스 값에서 뽑은 원시 iCloud 값. 상태 판정을 iCloud 없이 시험하려고 분리했다.
public struct CloudResourceSnapshot: Equatable {
    public var isUbiquitous = false
    /// `URLUbiquitousItemDownloadingStatus.rawValue`(current / downloaded / notDownloaded).
    public var downloadingStatus: String?
    public var isDownloading = false
    public var isUploading = false
    /// nil이면 알 수 없음. `false`이고 올리는 중이 아니면 올리기 대기로 본다.
    public var isUploaded: Bool?
    public var downloadingError: String?
    public var uploadingError: String?
    public var isShared = false
    public var percentDownloaded: Double?
    public var percentUploaded: Double?

    public init() {}
}

public enum CloudSyncStatus {
    /// 우선순위: iCloud 아님 → 오류 → 내려받는 중 → 올리는 중 → 자리 표시자 → 최신.
    public static func info(for snapshot: CloudResourceSnapshot) -> CloudSyncInfo {
        guard snapshot.isUbiquitous else { return .notInCloud }
        let shared = snapshot.isShared
        if let message = snapshot.downloadingError ?? snapshot.uploadingError {
            return CloudSyncInfo(state: .error(message), isShared: shared)
        }
        if snapshot.isDownloading {
            return CloudSyncInfo(state: .downloading(percent: snapshot.percentDownloaded), isShared: shared)
        }
        if snapshot.isUploading || snapshot.isUploaded == false {
            return CloudSyncInfo(state: .uploading(percent: snapshot.percentUploaded), isShared: shared)
        }
        if snapshot.downloadingStatus == URLUbiquitousItemDownloadingStatus.notDownloaded.rawValue {
            return CloudSyncInfo(state: .notDownloaded, isShared: shared)
        }
        return CloudSyncInfo(state: .current, isShared: shared)
    }
}
