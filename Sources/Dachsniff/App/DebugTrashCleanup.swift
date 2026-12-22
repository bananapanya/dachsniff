import DachsniffCore
import Foundation

/// 스냅샷 시나리오가 사용자의 휴지통에 넣은 파일을 끝날 때 치운다.
///
/// 되돌려 놓은 뒤에는 휴지통의 그 이름을 다른 항목(사용자가 방금 버린 파일)이 쓸 수 있다. 이름이 아니라 파일 번호로
/// 확인해, 시나리오가 넣은 바로 그 파일일 때만 지운다.
enum DebugTrashCleanup {
    private static var items: [(url: URL, inode: Int)] = []

    /// 파일 작업이 끝날 때마다 부른다.
    static func note(_ result: FileOperationResult) {
        for case let .trashed(_, url) in result.record.effects where url.path.contains("/.Trash/") {
            if let inode = inode(url) { items.append((url, inode)) }
        }
    }

    static func removeLeftovers() {
        for item in items where inode(item.url) == item.inode {
            let removed = (try? FileManager.default.removeItem(at: item.url)) != nil
            DebugSnapshot.log("휴지통 \(removed ? "정리" : "정리 실패"): \(item.url.lastPathComponent)")
        }
        items = []
    }

    private static func inode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int
    }
}
