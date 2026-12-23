import Foundation

/// 항목의 iCloud 상태를 읽고 다운로드·제거(비우기)를 요청한다. 디스크를 건드리므로 백그라운드에서 부른다.
public struct CloudSyncReader {
    private static let detailKeys: Set<URLResourceKey> = [
        .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey,
        .ubiquitousItemIsUploadingKey, .ubiquitousItemIsUploadedKey,
        .ubiquitousItemDownloadingErrorKey, .ubiquitousItemUploadingErrorKey,
        .ubiquitousItemIsSharedKey,
    ]
    /// 공개 키 목록에는 없지만 시스템이 아직 돌려주는 진행률 키. 없으면 nil로 둔다.
    private static let percentDownloadedKey = URLResourceKey("NSURLUbiquitousItemPercentDownloadedKey")
    private static let percentUploadedKey = URLResourceKey("NSURLUbiquitousItemPercentUploadedKey")

    public init() {}

    // MARK: - 읽기

    public func status(of url: URL) -> CloudSyncInfo {
        CloudSyncStatus.info(for: snapshot(of: url))
    }

    /// iCloud 항목이 아니면 상세 키를 읽지 않고 바로 돌려준다(일반 폴더 목록에서 값싸게 하려고).
    public func snapshot(of url: URL) -> CloudResourceSnapshot {
        var snapshot = CloudResourceSnapshot()
        let fresh = URL(fileURLWithPath: url.path, isDirectory: false)
        guard let first = try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey]),
              first.isUbiquitousItem == true else { return snapshot }
        snapshot.isUbiquitous = true
        guard let values = try? fresh.resourceValues(forKeys: Self.detailKeys) else {
            // 상세 정보 읽기 실패를 동기화 완료로 판정하면 내용 제거가 켜진다.
            snapshot.downloadingError = "iCloud 상태를 읽을 수 없습니다."
            return snapshot
        }

        snapshot.downloadingStatus = values.ubiquitousItemDownloadingStatus?.rawValue
        snapshot.isDownloading = values.ubiquitousItemIsDownloading ?? false
        snapshot.isUploading = values.ubiquitousItemIsUploading ?? false
        snapshot.isUploaded = values.ubiquitousItemIsUploaded
        snapshot.downloadingError = values.ubiquitousItemDownloadingError?.localizedDescription
        snapshot.uploadingError = values.ubiquitousItemUploadingError?.localizedDescription
        snapshot.isShared = values.ubiquitousItemIsShared ?? false
        if snapshot.isDownloading { snapshot.percentDownloaded = Self.percent(Self.percentDownloadedKey, fresh) }
        if snapshot.isUploading { snapshot.percentUploaded = Self.percent(Self.percentUploadedKey, fresh) }
        return snapshot
    }

    private static func percent(_ key: URLResourceKey, _ url: URL) -> Double? {
        var value: AnyObject?
        guard (try? (url as NSURL).getResourceValue(&value, forKey: key)) != nil,
              let number = value as? NSNumber else { return nil }
        return min(max(number.doubleValue, 0), 100)
    }

    // MARK: - 요청

    public enum Action {
        case download, evict

        public func applies(to info: CloudSyncInfo) -> Bool {
            switch self {
            case .download: return info.canDownload
            case .evict: return info.canEvict
            }
        }

        fileprivate var title: String { self == .download ? "내용을 iCloud에서 다운로드하지" : "다운로드를 제거하지" }
    }

    /// 자리 표시자를 내려받기 시작한다. 완료는 기다리지 않는다.
    public func requestDownload(of url: URL) throws {
        _ = try perform(.download, on: url, allowLocal: false)
    }

    /// 이 Mac의 내려받은 내용을 지우고 자리 표시자만 남긴다. iCloud에는 그대로 남는다.
    public func evict(_ url: URL) throws {
        _ = try perform(.evict, on: url, allowLocal: false)
    }

    /// 혼합 선택에서는 메뉴를 연 뒤 상태가 바뀐 파일이나 일반 파일을 건너뛴다.
    public func performIfApplicable(_ action: Action, on url: URL) throws -> Bool {
        try perform(action, on: url, allowLocal: true)
    }

    private func perform(_ action: Action, on url: URL, allowLocal: Bool) throws -> Bool {
        let info = status(of: url)
        if !allowLocal, info.state == .notInCloud {
            throw FileAttributeError(action: action.title, fileName: url.lastPathComponent, reason: .notSynced)
        }
        guard action.applies(to: info) else { return false }
        do {
            switch action {
            case .download: try FileManager.default.startDownloadingUbiquitousItem(at: url)
            case .evict: try FileManager.default.evictUbiquitousItem(at: url)
            }
            return true
        } catch {
            throw FileAttributeError.make(error, action: action.title, url: url)
        }
    }
}
