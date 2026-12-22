import Foundation

/// 비교하며 찾은 것. 끝나면 이름순으로 정리해 `FolderComparison`이 된다.
struct FolderCompareOutcome {
    struct Row: Equatable {
        var status: FolderCompareRow.Status
        var paths: BothSides<String>
        var items: BothSides<SeenItem?>
        var pending: [PendingContent] = []
        /// 안에 읽지 못한 폴더가 있는 패키지. 읽은 파일이 모두 같아도 같다고 할 수 없다.
        var isIncomplete = false
    }

    var rows: [Row] = []
    var units: [FolderCompareUnit] = []
    var unchecked = UncheckedItems()
    var examinedCount = 0
    var unread: [FolderComparison.Unread] = []
    var unreadCount = 0
    var skippedVolumeCount = 0

    func comparison(roots: BothSides<URL>, checksContents: Bool) -> FolderComparison {
        var found = rows, unchecked = unchecked
        for unit in units {
            switch unit.result(checksContents: checksContents) {
            case .same: break
            case .different(let row): found.append(row)
            case .unchecked(let row): unchecked.packages.append(row)
            }
        }
        var pending: [Int: [PendingContent]] = [:]
        let sorted = Self.order(found.map(\.paths.left)).enumerated().map { id, index -> FolderCompareRow in
            let row = found[index]
            if !row.pending.isEmpty {
                pending[id] = row.pending
            } else if row.status == .datesDiffer, let left = row.items.left, let right = row.items.right {
                pending[id] = [PendingContent(
                    paths: row.paths, size: left.size, modified: BothSides(left: left.modified, right: right.modified), looksSame: false)]
            }
            return FolderCompareRow(id: id, status: row.status, paths: row.paths, items: row.items)
        }
        return FolderComparison(
            roots: roots, rows: sorted, examinedCount: examinedCount,
            unread: unread.sorted { ($0.path, $0.side == .left ? 0 : 1) < ($1.path, $1.side == .left ? 0 : 1) },
            unreadCount: unreadCount, skippedVolumeCount: skippedVolumeCount,
            contentCheck: checksContents ? .init(totalCount: pending.count + unchecked.count) : nil,
            pendingContents: pending, unchecked: unchecked, firstUncheckedID: sorted.count)
    }

    /// 폴더마다 이름순(Finder와 같은 비교)으로 늘어놓은 순서. 하위 폴더의 항목은 그 폴더 이름의 자리에 모인다.
    /// 경로를 통째로 비교하면 "/"가 글자로 섞여 같은 폴더의 항목이 흩어진다.
    static func order(_ paths: [String]) -> [Int] {
        struct Folder {
            var children: [(name: String, index: Int?, path: String)] = []
        }
        var folders: [String: Folder] = ["": Folder()]

        func ensureFolder(_ path: String) {
            guard folders[path] == nil else { return }
            folders[path] = Folder()
            let parent = split(path).parent
            ensureFolder(parent)
            folders[parent]?.children.append((split(path).name, nil, path))
        }
        func split(_ path: String) -> (parent: String, name: String) {
            guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return ("", path) }
            return (String(path[..<slash]), String(path[path.utf8.index(after: slash)...]))
        }

        for (index, path) in paths.enumerated() {
            let (parent, name) = split(path)
            ensureFolder(parent)
            folders[parent]?.children.append((name, index, path))
        }
        var result: [Int] = []
        result.reserveCapacity(paths.count)
        // 깊은 폴더에서 스택이 넘치지 않게 재귀 대신 더미를 쓴다.
        var waiting: [(index: Int?, path: String)] = [(nil, "")]
        while let next = waiting.popLast() {
            if let index = next.index {
                result.append(index)
                continue
            }
            let children = (folders[next.path]?.children ?? []).sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            waiting += children.reversed().map { ($0.index, $0.path) }
        }
        return result
    }
}

/// 안을 합쳐 한 줄로 보일 폴더 하나(한쪽에만 있는 폴더, 패키지). 여러 스레드가 안을 나눠 읽는다.
final class FolderCompareUnit {
    private let paths: BothSides<String>
    /// 폴더 자신의 수정일. 그쪽에 없으면 nil.
    private let folderDates: BothSides<Int64?>
    private let lock = NSLock()
    private var tallies = BothSides(left: FolderTally(), right: FolderTally())
    private var differs = false
    private var isIncomplete = false
    private var pending: [PendingContent] = []
    private var unchecked: [PendingContent] = []

    enum Result {
        /// 양쪽이 같거나, 다 읽지 못해 다르다고 말할 수 없다.
        case same
        case different(FolderCompareOutcome.Row)
        /// 크기와 수정일은 모두 같다. 내용을 읽어 보고 다를 때만 줄로 보인다.
        case unchecked(FolderCompareOutcome.Row)
    }

    init(paths: BothSides<String>, folderDates: BothSides<Int64?>) {
        self.paths = paths
        self.folderDates = folderDates
    }

    convenience init(paths: BothSides<String>, folderDates: BothSides<Int64>) {
        self.init(paths: paths, folderDates: folderDates.map(Optional.some))
    }

    /// 안을 다 읽지 못했다.
    func markIncomplete() {
        lock.lock()
        isIncomplete = true
        lock.unlock()
    }

    func add(_ part: BothSides<FolderTally>, differs partDiffers: Bool, pending more: [PendingContent], unchecked same: [PendingContent]) {
        lock.lock()
        tallies.left.add(part.left)
        tallies.right.add(part.right)
        differs = differs || partDiffers
        pending += more
        unchecked += same
        lock.unlock()
    }

    /// 다 읽은 뒤의 결과.
    /// - Parameter checksContents: 내용까지 비교하는지. 그러면 이미 다르거나 다 읽지 못한 패키지도 나머지 파일을 읽어 본다.
    ///   손상된 파일이 섞인 패키지를 최신이라고 하거나, 확인하지 않은 패키지를 말없이 넘기지 않기 위해서다.
    func result(checksContents: Bool) -> Result {
        lock.lock()
        defer { lock.unlock() }
        let items = BothSides(
            left: folderDates.left.map(tallies.left.item), right: folderDates.right.map(tallies.right.item))
        func row(_ status: FolderCompareRow.Status) -> FolderCompareOutcome.Row {
            FolderCompareOutcome.Row(status: status, paths: paths, items: items)
        }
        if items.right == nil { return .different(row(.only(.left))) }
        if items.left == nil { return .different(row(.only(.right))) }
        if differs {
            var different = row(.contentsDiffer)
            different.pending = unchecked
            return .different(different)
        }
        if isIncomplete && !checksContents || pending.isEmpty && unchecked.isEmpty { return .same }
        var undecided = row(.datesDiffer)
        undecided.pending = unchecked + pending
        undecided.isIncomplete = isIncomplete
        return pending.isEmpty || isIncomplete ? .unchecked(undecided) : .different(undecided)
    }
}
