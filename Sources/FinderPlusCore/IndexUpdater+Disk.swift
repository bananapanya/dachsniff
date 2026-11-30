import Foundation

typealias DiskAttributes = (kind: EntryFlags, size: Int64, modified: Int64)

/// 갱신기가 본 디스크의 한 경로.
enum DiskState: Equatable {
    case present(DiskAttributes)
    case missing
    /// 호출이 시간 안에 안 끝났다(개인정보 보호 동의 대기 등). 있는지 없는지 모른다.
    case blocked

    static func == (lhs: DiskState, rhs: DiskState) -> Bool {
        switch (lhs, rhs) {
        case (.missing, .missing), (.blocked, .blocked): return true
        case let (.present(a), .present(b)): return a.kind == b.kind && a.size == b.size && a.modified == b.modified
        default: return false
        }
    }
}

// MARK: - 시간 제한을 둔 디스크 읽기

extension IndexUpdater {
    /// `lstat`. 막히면 그 상위 폴더를 막힌 목록에 넣는다(형제 경로도 같은 이유로 막히므로).
    func diskState(_ path: String) -> DiskState {
        let key = CanonicalPath.parent(of: path) ?? path
        guard let result = disk.run(blockKey: key, { DirectoryScanner.attributes(of: path) }) else { return .blocked }
        return result.map(DiskState.present) ?? .missing
    }

    /// 폴더 한 단계. 막히면 nil.
    func diskListing(_ directory: String) -> Result<DirectoryListing, DirectoryScanner.Failure>? {
        let lister = builder.lister
        return disk.run(blockKey: directory) { lister(directory) }
    }
}
