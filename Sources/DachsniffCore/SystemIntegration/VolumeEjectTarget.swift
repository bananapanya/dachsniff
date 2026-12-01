import Foundation

extension VolumeInfo {
    /// 사이드바의 꺼내기 단추와 "꺼내기" 메뉴를 보일지(`VolumeEjectPolicy`와 같은 기준).
    public var canEject: Bool {
        VolumeEjectPolicy.isEjectable(
            path: url.standardizedFileURL.path, isMountPoint: true, isRootFileSystem: isBoot,
            isEjectable: isEjectable, isRemovable: isRemovable, isLocal: isLocal)
    }
}

/// "꺼내기"(⌘E)가 꺼낼 볼륨을 정한다.
///
/// - 대상 항목 가운데 꺼낼 수 있는 볼륨의 루트(마운트 지점)가 있으면 그것들(예: /Volumes에서 볼륨을 골랐을 때).
/// - 대상 항목이 없으면 지금 폴더가 들어 있는 꺼낼 수 있는 볼륨(Finder가 앞 창의 볼륨을 꺼내는 것과 같다).
/// - 대상 항목이 있는데 볼륨 루트가 아니면 꺼내지 않는다(실수로 다른 볼륨을 꺼내지 않게).
public enum VolumeEjectTarget {
    public static func volumes(actionItems: [URL], currentFolder: URL, ejectable: [VolumeInfo]) -> [VolumeInfo] {
        let candidates = ejectable.filter(\.canEject)
        guard !actionItems.isEmpty else {
            return containing(currentFolder, in: candidates).map { [$0] } ?? []
        }
        let keys = Set(actionItems.map(key))
        return candidates.filter { keys.contains(key($0.url)) }
    }

    /// `url`이 들어 있는 볼륨(가장 깊은 마운트 지점).
    public static func containing(_ url: URL, in volumes: [VolumeInfo]) -> VolumeInfo? {
        let path = key(url)
        return volumes
            .filter { isSame(path, orInside: key($0.url)) }
            .max { key($0.url).count < key($1.url).count }
    }

    /// `path`가 `volume` 자신이거나 그 안인지(폴더 경계로 비교).
    public static func isSame(_ path: String, orInside volume: String) -> Bool {
        path == volume || path.hasPrefix(volume == "/" ? "/" : volume + "/")
    }

    /// 메뉴 제목: "“USB” 꺼내기", 여럿이면 "항목 2개 꺼내기", 없으면 "꺼내기".
    public static func menuTitle(for volumes: [VolumeInfo]) -> String {
        switch volumes.count {
        case 0: return "꺼내기"
        case 1: return "“\(volumes[0].name)” 꺼내기"
        default: return "항목 \(volumes.count)개 꺼내기"
        }
    }

    static func key(_ url: URL) -> String {
        let path = url.standardizedFileURL.path.precomposedStringWithCanonicalMapping
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
