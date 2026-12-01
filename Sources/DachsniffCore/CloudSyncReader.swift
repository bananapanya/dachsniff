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
        guard let values = try? fresh.resourceValues(forKeys: Self.detailKeys) else { return snapshot }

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

    /// 자리 표시자를 내려받기 시작한다. 완료는 기다리지 않는다(진행은 `status(of:)`로 본다).
    public func requestDownload(of url: URL) throws {
        try perform("iCloud 다운로드", on: url) { try FileManager.default.startDownloadingUbiquitousItem(at: $0) }
    }

    /// 이 Mac의 내려받은 내용을 지우고 자리 표시자만 남긴다. iCloud에는 그대로 남는다.
    public func evict(_ url: URL) throws {
        try perform("iCloud 내용 제거", on: url) { try FileManager.default.evictUbiquitousItem(at: $0) }
    }

    private func perform(_ action: String, on url: URL, _ operation: (URL) throws -> Void) throws {
        guard snapshot(of: url).isUbiquitous else {
            throw FileAttributeError(action: action, fileName: url.lastPathComponent, reason: .notSynced)
        }
        do {
            try operation(url)
        } catch {
            throw FileAttributeError.make(error, action: action, url: url)
        }
    }
}
