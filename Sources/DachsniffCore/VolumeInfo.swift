import Foundation

/// 마운트된 볼륨 하나의 표시용 스냅샷.
public struct VolumeInfo: Equatable {
    public let url: URL
    public let name: String
    /// 시동 볼륨(`/`)인지.
    public let isBoot: Bool
    public let isEjectable: Bool
    public let isRemovable: Bool
    public let isInternal: Bool
    /// 로컬 볼륨이면 true, 네트워크 볼륨이면 false.
    public let isLocal: Bool
    /// 바이트. 알 수 없으면 nil.
    public let totalCapacity: Int64?
    /// 바이트. 지울 수 있는 캐시 등을 포함한 "사용 가능" 용량(Finder 표시와 같은 기준).
    public let availableCapacity: Int64?
    /// 읽기 전용으로 마운트됐는지(디스크 이미지 등).
    public let isReadOnly: Bool
    /// Time Machine 백업 디스크인지(`TimeMachineVolume`). 로컬 볼륨만 확인한다.
    public let isTimeMachineBackup: Bool

    public init(
        url: URL,
        name: String,
        isBoot: Bool = false,
        isEjectable: Bool = false,
        isRemovable: Bool = false,
        isInternal: Bool = true,
        isLocal: Bool = true,
        totalCapacity: Int64? = nil,
        availableCapacity: Int64? = nil,
        isReadOnly: Bool = false,
        isTimeMachineBackup: Bool = false
    ) {
        self.url = url
        self.name = name
        self.isBoot = isBoot
        self.isEjectable = isEjectable
        self.isRemovable = isRemovable
        self.isInternal = isInternal
        self.isLocal = isLocal
        self.totalCapacity = totalCapacity
        self.availableCapacity = availableCapacity
        self.isReadOnly = isReadOnly
        self.isTimeMachineBackup = isTimeMachineBackup
    }

    public var isNetwork: Bool { !isLocal }
}

extension URLResourceValues {
    public static let availableCapacityKeys: Set<URLResourceKey> = [
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
    ]

    /// 볼륨에 남은 공간(지울 수 있는 공간 포함). `availableCapacityKeys`로 읽은 값에서 구한다.
    /// 시동 디스크가 아닌 볼륨은 "중요 용도" 값이 0으로 오므로 그때는 일반 값을 쓴다.
    public var availableCapacity: Int64? {
        if let important = volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return volumeAvailableCapacity.map(Int64.init)
    }
}

/// 마운트된 볼륨 목록을 읽는다. 네트워크 볼륨은 응답이 늦을 수 있으므로 백그라운드에서 부른다.
public struct VolumeLister {
    private static let keys: [URLResourceKey] = [
        .volumeLocalizedNameKey, .volumeNameKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey,
        .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey,
        .volumeTotalCapacityKey, .volumeIsReadOnlyKey,
    ] + URLResourceValues.availableCapacityKeys

    public init() {}

    /// 숨김 볼륨은 뺀다. 순서는 `ordered(_:)`를 따른다.
    public func volumes() -> [VolumeInfo] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Self.keys,
            options: [.skipHiddenVolumes]
        ) ?? []
        let backups = TimeMachineVolume.Checker()
        return Self.ordered(urls.compactMap { makeVolume($0, backups: backups) })
    }

    /// 시동 볼륨, 로컬 볼륨, 네트워크 볼륨 순. 같은 종류 안에서는 이름순.
    public static func ordered(_ volumes: [VolumeInfo]) -> [VolumeInfo] {
        volumes.sorted { lhs, rhs in
            if lhs.isBoot != rhs.isBoot { return lhs.isBoot }
            if lhs.isLocal != rhs.isLocal { return lhs.isLocal }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func makeVolume(_ url: URL, backups: TimeMachineVolume.Checker) -> VolumeInfo? {
        guard let values = try? url.resourceValues(forKeys: Set(Self.keys)) else { return nil }
        // 숨김 옵션을 빠져나온 시스템 볼륨(탐색 불가)도 Finder처럼 뺀다.
        if values.volumeIsBrowsable == false { return nil }

        let isBoot = values.volumeIsRootFileSystem ?? (url.path == "/")
        let isLocal = values.volumeIsLocal ?? true
        return VolumeInfo(
            url: url,
            name: values.volumeLocalizedName ?? values.volumeName ?? url.lastPathComponent,
            isBoot: isBoot,
            isEjectable: values.volumeIsEjectable ?? false,
            isRemovable: values.volumeIsRemovable ?? false,
            isInternal: values.volumeIsInternal ?? false,
            isLocal: isLocal,
            totalCapacity: values.volumeTotalCapacity.map(Int64.init),
            availableCapacity: values.availableCapacity,
            isReadOnly: values.volumeIsReadOnly ?? false,
            // 네트워크 볼륨은 묻지 않는다(응답 없는 서버에서 더 멈추지 않게). 네트워크 백업은 디스크 이미지로 붙어 로컬 볼륨으로 보인다.
            isTimeMachineBackup: !isBoot && isLocal && backups.isBackupDestination(url)
        )
    }
}
