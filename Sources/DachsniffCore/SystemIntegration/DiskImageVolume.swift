import DiskArbitration
import Foundation

/// 디스크 이미지(DMG)가 붙은 볼륨 알아보기. 읽기 전용이라는 것만으로는 외장 디스크(NTFS 등)와 구별되지 않는다.
public enum DiskImageVolume {
    /// `url`(볼륨 루트)이 디스크 이미지인지. 알 수 없으면 false.
    public static func isDiskImage(_ url: URL) -> Bool {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
              let description = DADiskCopyDescription(disk) as? [CFString: Any] else { return false }
        return description[kDADiskDescriptionDeviceModelKey] as? String == "Disk Image"
    }
}
