import Foundation

/// 볼륨이 받는 파일 크기의 한도.
extension FileOperationEngine {
    /// FAT32처럼 파일 크기에 한도가 있는 볼륨이면, 몇 GB를 쓴 뒤에 실패하지 않게 넘는 파일을 먼저 찾는다.
    func requireFits(_ source: URL, in folder: URL) throws {
        guard let device = FileSystemPrimitives.device(folder) else { return }
        let limit: Int64?
        if let known = fileSizeLimits[device] {
            limit = known
        } else {
            let volume = try? folder.resourceValues(forKeys: [.volumeMaximumFileSizeKey]).volumeMaximumFileSize.map(Int64.init)
            limit = (context.tuning.maximumFileSize ?? volume).flatMap { $0 > 0 && $0 < 1 << 50 ? $0 : nil }
            fileSizeLimits[device] = .some(limit)
        }
        guard let limit else { return }
        func check(_ url: URL) throws {
            if FileSystemPrimitives.fileSize(url) > limit { throw FileOperationError(.fileTooLarge, url: url) }
        }
        try check(source)
        guard FileSystemPrimitives.isDirectory(source),
              let children = fileManager.enumerator(at: source, includingPropertiesForKeys: nil) else { return }
        for case let child as URL in children {
            try context.checkpoint()
            try check(child)
        }
    }
}
