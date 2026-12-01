import DiskArbitration
import Foundation
import IOKit

/// Time Machine 백업 디스크 알아보기. 백업 디스크는 같은 파일이 수없이 겹쳐 있어 색인하지 않는다.
///
/// - HFS+ 백업 디스크(macOS 10.15까지): 볼륨 맨 위에 `Backups.backupdb` 폴더가 있다(폴더 하나를 `stat`).
/// - APFS 백업 디스크(macOS 11부터): APFS 볼륨 역할이 "Backup"이다. IORegistry의 `AppleAPFSVolume`이 가진
///   `Role` 속성을 DiskArbitration으로 찾아 읽는다(커널 안의 값이라 디스크를 읽지 않는다).
///
/// 볼륨을 읽으므로 백그라운드에서 부른다(`VolumeLister`가 그렇게 한다).
public enum TimeMachineVolume {
    /// 볼륨 목록 하나를 읽는 동안 DiskArbitration 세션 하나를 같이 쓴다.
    public final class Checker {
        private let session = DASessionCreate(kCFAllocatorDefault)

        public init() {}

        /// `url`(볼륨 루트)이 Time Machine 백업 디스크인지.
        public func isBackupDestination(_ url: URL) -> Bool {
            TimeMachineVolume.hasBackupDatabase(url) || roles(of: url).contains("Backup")
        }

        /// APFS 볼륨 역할(예: "System", "Data", "Backup"). APFS가 아니거나 알 수 없으면 빈 배열.
        public func roles(of url: URL) -> [String] {
            guard let session,
                  let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL) else { return [] }
            let media = DADiskCopyIOMedia(disk)
            guard media != IO_OBJECT_NULL else { return [] }
            defer { IOObjectRelease(media) }
            // 스냅샷으로 마운트된 볼륨(시동 볼륨 등)은 부모 볼륨이 역할을 갖는다. 자신부터 위로 찾는다.
            let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
            let value = IORegistryEntrySearchCFProperty(media, kIOServicePlane, "Role" as CFString, kCFAllocatorDefault, options)
            if let roles = value as? [String] { return roles }
            if let role = value as? String { return [role] }
            return []
        }
    }

    /// HFS+ Time Machine 백업 디스크의 표시(`Backups.backupdb` 폴더)가 볼륨 맨 위에 있는지.
    public static func hasBackupDatabase(_ url: URL) -> Bool {
        var info = stat()
        let path = url.appendingPathComponent("Backups.backupdb").path
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR
    }
}
