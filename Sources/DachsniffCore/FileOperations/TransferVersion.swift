import Foundation

/// 경로가 같은 다른 파일과, 같은 파일의 내용 변경을 모두 검사한다. 심볼릭 링크는 따라가지 않는다.
struct TransferVersion: Equatable {
    let device: dev_t
    let inode: ino_t
    let size: off_t
    let seconds: Int
    let nanoseconds: Int

    /// 항목 자신("")과 그 아래 전체. 키는 `url` 기준의 상대 경로다.
    static func tree(_ url: URL, checkpoint: () throws -> Void) rethrows -> [String: TransferVersion] {
        var result: [String: TransferVersion] = [:]
        result[""] = TransferVersion(url)
        guard FileSystemPrimitives.isDirectory(url) else { return result }
        guard let entries = FileManager().enumerator(atPath: url.path) else { return result }
        // 항목이 수십만 개면 임시 객체가 끝까지 쌓인다. 묶음마다 놓는다.
        var finished = false
        while !finished {
            try autoreleasepool {
                for _ in 0..<128 {
                    guard let entry = entries.nextObject() else { finished = true; return }
                    guard let path = entry as? String else { continue }
                    try checkpoint()
                    result[path] = TransferVersion(url.appendingPathComponent(path))
                }
            }
        }
        return result
    }

    init?(_ url: URL) {
        guard let info = FileSystemPrimitives.lstatInfo(url) else { return nil }
        device = info.st_dev
        // ExFAT·FAT32에서는 빈 파일의 inode가 이름을 바꿀 때 달라진다. 빈 파일끼리는 바뀌어도 잃을 내용이 없다.
        inode = info.st_size == 0 && info.st_mode & S_IFMT == S_IFREG ? 0 : info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }
}
