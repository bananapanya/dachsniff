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

    public init(
        url: URL,
        name: String,
        isBoot: Bool = false,
        isEjectable: Bool = false,
        isRemovable: Bool = false,
        isInternal: Bool = true,
        isLocal: Bool = true,
        totalCapacity: Int64? = nil,
        availableCapacity: Int64? = nil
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
    }

    public var isNetwork: Bool { !isLocal }
}

/// 마운트된 볼륨 목록을 읽는다. 네트워크 볼륨은 응답이 늦을 수 있으므로 백그라운드에서 부른다.
public struct VolumeLister {
    private static let keys: [URLResourceKey] = [
        .volumeLocalizedNameKey, .volumeNameKey, .volumeIsRootFileSystemKey, .volumeIsBrowsableKey,
        .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey,
        .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
    ]

    public init() {}

    /// 숨김 볼륨은 뺀다. 순서는 `ordered(_:)`를 따른다.
    public func volumes() -> [VolumeInfo] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Self.keys,
            options: [.skipHiddenVolumes]
        ) ?? []
        return Self.ordered(urls.compactMap(makeVolume))
    }

    /// 시동 볼륨, 로컬 볼륨, 네트워크 볼륨 순. 같은 종류 안에서는 이름순.
    public static func ordered(_ volumes: [VolumeInfo]) -> [VolumeInfo] {
        volumes.sorted { lhs, rhs in
            if lhs.isBoot != rhs.isBoot { return lhs.isBoot }
            if lhs.isLocal != rhs.isLocal { return lhs.isLocal }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func makeVolume(_ url: URL) -> VolumeInfo? {
        guard let values = try? url.resourceValues(forKeys: Set(Self.keys)) else { return nil }
        // 숨김 옵션을 빠져나온 시스템 볼륨(탐색 불가)도 Finder처럼 뺀다.
        if values.volumeIsBrowsable == false { return nil }

        let available = values.volumeAvailableCapacityForImportantUsage
            ?? values.volumeAvailableCapacity.map(Int64.init)
        return VolumeInfo(
            url: url,
            name: values.volumeLocalizedName ?? values.volumeName ?? url.lastPathComponent,
            isBoot: values.volumeIsRootFileSystem ?? (url.path == "/"),
            isEjectable: values.volumeIsEjectable ?? false,
            isRemovable: values.volumeIsRemovable ?? false,
            isInternal: values.volumeIsInternal ?? false,
            isLocal: values.volumeIsLocal ?? true,
            totalCapacity: values.volumeTotalCapacity.map(Int64.init),
            availableCapacity: available
        )
    }
}
