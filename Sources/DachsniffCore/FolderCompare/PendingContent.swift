import Foundation

/// 크기가 같아 내용을 비교해야 하는 파일 한 쌍.
struct PendingContent: Equatable {
    /// 비교한 폴더에서의 상대 경로.
    let paths: BothSides<String>
    let size: Int64
    /// 목록을 만들 때의 수정일. 읽기 전에 바뀌었는지 가린다.
    let modified: BothSides<Int64>
    /// 수정일도 같은지. 그런데 내용이 다르면 손상됐을 수 있다.
    let looksSame: Bool
}

extension BothSides where Value == String {
    /// 양쪽 경로가 바이트까지 같으면 글자를 한 벌만 담는다.
    var sharingEqual: BothSides { left.utf8.elementsEqual(right.utf8) ? BothSides(left: left, right: left) : self }
}

/// 내용까지 비교할, 크기와 수정일이 같은 항목들. 파일이 백만 개를 넘을 수 있어 줄보다 작게 담는다.
struct UncheckedItems: Equatable {
    struct File: Equatable {
        let paths: BothSides<String>
        let size: Int64
        let modified: BothSides<Int64>
    }

    var files: [File] = []
    var packages: [FolderCompareOutcome.Row] = []

    var count: Int { files.count + packages.count }

    func path(at index: Int) -> String {
        index < files.count ? files[index].paths.left : packages[index - files.count].paths.left
    }

    func contents(at index: Int) -> [PendingContent] {
        guard index < files.count else { return packages[index - files.count].pending }
        let file = files[index]
        return [PendingContent(paths: file.paths, size: file.size, modified: file.modified, looksSame: true)]
    }

    func isIncomplete(at index: Int) -> Bool {
        index >= files.count && packages[index - files.count].isIncomplete
    }

    /// 내용이 다르다고 밝혀진 항목의 줄.
    func row(at index: Int, id: Int) -> FolderCompareRow {
        guard index < files.count else {
            let package = packages[index - files.count]
            return FolderCompareRow(id: id, status: .contentsDiffer, paths: package.paths, items: package.items)
        }
        let file = files[index]
        return FolderCompareRow(
            id: id, status: .contentsDiffer, paths: file.paths,
            items: file.modified.map { SeenItem(kind: .file, size: file.size, modified: $0) })
    }
}

public enum FolderContentMatch: Equatable {
    case same, different
    /// 크기와 수정일이 같은데 내용이 다르다.
    case damaged
    /// 목록을 만든 뒤에 바뀌었다.
    case changed
    /// 읽을 수 없거나, iCloud에만 있어 읽으면 내려받게 되는 파일이다.
    case unknown
}
