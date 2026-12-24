import Foundation

/// 지금 붙어 있는 볼륨 목록. 커널이 들고 있는 값만 읽으므로 응답하지 않는 네트워크 볼륨이 있어도 멈추지 않는다.
public struct MountTable: Sendable {
    public struct Volume: Sendable {
        public let path: String
        public let isLocal: Bool

        public init(path: String, isLocal: Bool) {
            self.path = path
            self.isLocal = isLocal
        }

        fileprivate func contains(_ other: String) -> Bool {
            path == "/" || other == path || other.hasPrefix(path + "/")
        }
    }

    private let volumes: [Volume]

    public init(volumes: [Volume]) {
        self.volumes = volumes
    }

    public static func current() -> MountTable {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return MountTable(volumes: []) }
        // 묻는 사이에 볼륨이 늘 수 있어 넉넉히 잡는다.
        var entries = Array(repeating: statfs(), count: Int(count) + 8)
        let read = getfsstat(&entries, Int32(entries.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        return MountTable(volumes: entries.prefix(max(Int(read), 0)).map { entry in
            let path = withUnsafeBytes(of: entry.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return Volume(path: path, isLocal: entry.f_flags & UInt32(MNT_LOCAL) != 0)
        })
    }

    /// 외장 디스크처럼 `/Volumes`에 붙은 볼륨에 있는지. 붙어 있어도 잠들었으면 답하는 데 몇 초가 걸린다.
    public func isExternal(_ url: URL) -> Bool {
        url.path.hasPrefix("/Volumes/")
    }

    /// `url`이 있는지 지금 디스크에서 확인해도 되는지. 오래 기다릴 수 있는 네트워크 볼륨과, 아직 붙지 않아 확인해도
    /// 알 수 없는 볼륨(`/Volumes/이름`이 없다)이면 false.
    public func canCheck(_ url: URL) -> Bool {
        let path = url.path
        let volume = volumes.filter { $0.contains(path) }.max { $0.path.count < $1.path.count }
        if let volume, !volume.isLocal { return false }
        let parts = path.split(separator: "/", maxSplits: 2)
        guard parts.count >= 2, parts[0] == "Volumes" else { return true }
        let mountPoint = "/Volumes/" + parts[1]
        if let volume, volume.path.hasPrefix(mountPoint) { return true }
        // 시동 볼륨을 가리키는 링크나 사용자가 만든 폴더면 있다.
        var info = stat()
        return lstat(mountPoint, &info) == 0
    }
}
