import Foundation

/// 연결된 볼륨 중 퀵서치 색인에 볼륨 루트로 넣을 것을 고른다(`QuickSearchEngine.setVolumeRoots`에 줄 목록).
///
/// - 시동 볼륨은 넣지 않는다(기본 루트 `/`가 이미 색인한다).
/// - 시동 볼륨이 아닌 로컬 볼륨(외장 디스크, USB, 디스크 이미지, 다른 내장 파티션)은 "외장 볼륨 색인"이 켜져 있으면 넣는다(기본 켬).
/// - 네트워크 볼륨은 "네트워크 볼륨 색인"이 켜져 있을 때만 넣는다(기본 끔). FSEvents는 다른 컴퓨터가 바꾼 것을 알리지
///   않아 다시 연결해 훑을 때까지 낡고, 네트워크 너머로 훑는 것은 느리다.
/// - 사용자가 색인에서 뺀 폴더(그 볼륨 자신이나 그 위)와 Time Machine 백업 디스크는 넣지 않는다.
public struct VolumeIndexPolicy: Equatable {
    public var indexesExternalVolumes: Bool
    public var indexesNetworkVolumes: Bool

    public init(indexesExternalVolumes: Bool = true, indexesNetworkVolumes: Bool = false) {
        self.indexesExternalVolumes = indexesExternalVolumes
        self.indexesNetworkVolumes = indexesNetworkVolumes
    }

    /// 볼륨 하나에 대한 판단. 넣지 않는 이유를 구분해 둔다(확인 로그용).
    public enum Decision: Equatable {
        case index
        case boot
        case externalDisabled
        case networkDisabled
        case excluded
        case timeMachineBackup
    }

    public func decision(for volume: VolumeInfo, isExcluded: (URL) -> Bool) -> Decision {
        if volume.isBoot || Self.rootPath(of: volume) == "/" { return .boot }
        if volume.isTimeMachineBackup { return .timeMachineBackup }
        if volume.isNetwork {
            guard indexesNetworkVolumes else { return .networkDisabled }
        } else {
            guard indexesExternalVolumes else { return .externalDisabled }
        }
        return isExcluded(volume.url) ? .excluded : .index
    }

    /// 볼륨 루트로 넘기는 경로(끝 `/`를 뗀 마운트 위치).
    public static func rootPath(of volume: VolumeInfo) -> String {
        rootPath(volume.url.path)
    }

    public static func rootPath(_ path: String) -> String {
        CanonicalPath.trimmed(path)
    }

    /// 색인할 볼륨 루트 경로(끝 `/` 없이), 주어진 순서대로 겹침 없이.
    public func roots(for volumes: [VolumeInfo], isExcluded: (URL) -> Bool) -> [String] {
        var roots: [String] = []
        for volume in volumes where decision(for: volume, isExcluded: isExcluded) == .index {
            let path = Self.rootPath(of: volume)
            if !roots.contains(path) { roots.append(path) }
        }
        return roots
    }
}
