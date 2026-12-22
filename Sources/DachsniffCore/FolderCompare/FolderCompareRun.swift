import Foundation

/// 비교 한 번. 폴더 쌍을 작업 더미에 넣고 여러 스레드가 나눠 읽는다. 네트워크 볼륨은 폴더마다 왕복 시간이 걸려,
/// 하나씩 읽으면 오래 기다리게 된다.
final class FolderCompareRun {
    struct Folder {
        /// 링크를 푼 경로.
        let path: String
        let identity: FileItemIdentity
        let isVolumeRoot: Bool
        /// 이 폴더 안에 있는, 비교하는 다른 쪽 폴더.
        var otherRoot: (name: String, identity: FileItemIdentity)?
    }

    struct Rules {
        var ignoresCase: Bool
        var hidesAttributeFiles: Bool
        /// 이 초만큼까지는 같은 수정일로 본다.
        var dateTolerance: Int64
        var list: (String) -> Result<DirectoryListing, DirectoryScanner.Failure>
    }

    /// 경로는 모두 비교하는 폴더에서의 상대 경로다.
    private enum Work {
        case folders(BothSides<String>)
        /// 한 줄로 합칠 폴더의 안. 그쪽에 없으면 nil. `isCompared`는 비교하는 항목 안인지.
        case inside(FolderCompareUnit, BothSides<String?>, isCompared: Bool)
    }

    private struct Shared {
        var outcome = FolderCompareOutcome()
        var progress = FolderComparer.Progress()
        var lastPublished = Date.distantPast
    }

    private static let workerCount = 8
    private static let unreadLimit = 100

    let folders: BothSides<Folder>
    let rules: Rules
    private let cancellation: SearchCancellation
    private let onProgress: (FolderComparer.Progress) -> Void
    private let queue = TraversalQueue<Work>([.folders(BothSides(left: "", right: ""))])
    private let lock = NSLock()
    private var shared = Shared()

    init(
        folders: BothSides<Folder>, rules: Rules, cancellation: SearchCancellation,
        onProgress: @escaping (FolderComparer.Progress) -> Void
    ) {
        self.folders = folders
        self.rules = rules
        self.cancellation = cancellation
        self.onProgress = onProgress
    }

    /// 다 읽을 때까지 기다린다. 취소하면 nil.
    func finish() -> FolderCompareOutcome? {
        for _ in 0..<Self.workerCount {
            let thread = Thread { [self] in work() }
            thread.name = "Dachsniff.FolderCompare"
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        // 응답 없는 볼륨을 읽다 멈춘 스레드는 깨울 수 없다. 취소하면 두고 간다.
        while !queue.waitUntilDone(timeout: 0.1) {
            if cancellation.isCancelled { queue.stop() }
        }
        return cancellation.isCancelled ? nil : locked {
            $0.outcome.examinedCount = $0.progress.examinedCount
            return $0.outcome
        }
    }

    // MARK: - 작업자

    private func work() {
        while case .item(let work) = queue.next() {
            autoreleasepool {
                switch work {
                case .folders(let paths): compare(paths)
                case .inside(let unit, let paths, let isCompared): lookInside(unit, paths, isCompared: isCompared)
                }
            }
            queue.finish()
        }
    }

    private func locked<Result>(_ body: (inout Shared) -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body(&shared)
    }

    // MARK: - 폴더 읽기

    private struct Contents {
        let path: String
        let names: [String]
        let items: [DirectoryListing.Item]
        /// 비교할 항목의 위치.
        let compared: [Int]
        /// 비교하지 않는 항목의 위치.
        let ignored: [Int]

        func childPath(_ index: Int) -> String { path.isEmpty ? names[index] : path + "/" + names[index] }
    }

    /// 폴더 한 단계. 읽지 못하면 적어 두고 nil. 일부만 읽었으면 있는 항목을 없다고 하게 되므로 읽지 못한 것으로 친다.
    private func read(_ path: String, on side: FolderCompareSide) -> Contents? {
        guard case .success(let listing) = rules.list(absolute(path, side)), !listing.lacksEntries else {
            locked {
                $0.outcome.unreadCount += 1
                if $0.outcome.unread.count < Self.unreadLimit {
                    $0.outcome.unread.append(FolderComparison.Unread(side: side, path: path))
                }
            }
            return nil
        }
        report(path, count: listing.items.count)
        let names = listing.items.indices.map(listing.name)
        // 디스크의 맨 위를 폴더로 백업했으면 관리용 항목이 백업에도 있을 수 있다. 한쪽만 거르면 디스크로 되돌려 보내게 된다.
        let isCompared = FolderCompareNames.isCompared(
            names, atVolumeRoot: path.isEmpty && (folders.left.isVolumeRoot || folders.right.isVolumeRoot),
            hidesAttributeFiles: rules.hidesAttributeFiles)
        return Contents(
            path: path, names: names, items: listing.items,
            compared: names.indices.filter { isCompared[$0] }, ignored: names.indices.filter { !isCompared[$0] })
    }

    func absolute(_ path: String, _ side: FolderCompareSide) -> String {
        path.isEmpty ? folders[side].path : CanonicalPath.child(path, of: folders[side].path)
    }

    private func report(_ path: String, count: Int) {
        let now = Date()
        let progress: FolderComparer.Progress? = locked {
            $0.progress.examinedCount += count
            $0.progress.currentPath = path
            guard now.timeIntervalSince($0.lastPublished) >= 0.1 else { return nil }
            $0.lastPublished = now
            return $0.progress
        }
        if let progress { onProgress(progress) }
    }

    /// 들어가지 않을 폴더인지: 다른 디스크가 연결된 자리이거나, 비교하는 다른 쪽 폴더다.
    private func isOutside(_ item: DirectoryListing.Item, _ path: String, _ side: FolderCompareSide) -> Bool {
        guard item.isDirectory else { return false }
        if item.isMountPoint {
            locked { $0.outcome.skippedVolumeCount += 1 }
            return true
        }
        guard let other = folders[side].otherRoot, CanonicalPath.lastComponent(of: path) == other.name else { return false }
        return FileItemIdentity(URL(fileURLWithPath: absolute(path, side))) == other.identity
    }

    // MARK: - 비교

    /// 양쪽에 다 있는 폴더.
    private func compare(_ paths: BothSides<String>) {
        let read = BothSides(left: self.read(paths.left, on: .left), right: self.read(paths.right, on: .right))
        // 한쪽만 읽었으면 다른 쪽에 없다고 말할 수 없다.
        guard let left = read.left, let right = read.right else { return }
        let contents = BothSides(left: left, right: right)
        let matches = match(contents)
        var rows: [FolderCompareOutcome.Row] = []
        var units: [FolderCompareUnit] = []
        var more: [Work] = []

        for pair in matches.pairs {
            let paths = BothSides(left: left.childPath(pair.left), right: right.childPath(pair.right))
            let items = BothSides(left: left.items[pair.left], right: right.items[pair.right])
            switch verdict(items, paths) {
            case .same:
                break
            case .folders:
                if isOutside(items.left, paths.left, .left) || isOutside(items.right, paths.right, .right) { continue }
                if isPackage(paths.left) {
                    let unit = FolderCompareUnit(paths: paths, folderDates: items.map(\.modified))
                    units.append(unit)
                    more.append(.inside(unit, paths.map { $0 }, isCompared: true))
                } else {
                    more.append(.folders(paths))
                }
            case .different(let status):
                rows.append(FolderCompareOutcome.Row(status: status, paths: paths, items: items.map { SeenItem($0) }))
            }
        }
        for side in FolderCompareSide.allCases {
            let folder = contents[side]
            for index in side == .left ? matches.onlyLeft : matches.onlyRight {
                let item = folder.items[index], path = folder.childPath(index)
                if isOutside(item, path, side) || isSpecial(item, path, side) { continue }
                var paths = BothSides(left: path, right: path)
                // 상위 폴더의 이름 표기가 다르면 다른 쪽의 것을 쓴다.
                let target = contents[side.other].path
                if target != folder.path { paths[side.other] = CanonicalPath.child(folder.names[index], of: target) }
                if item.isDirectory {
                    var dates = BothSides<Int64?>(left: nil, right: nil), inside = BothSides<String?>(left: nil, right: nil)
                    dates[side] = item.modified
                    inside[side] = path
                    let unit = FolderCompareUnit(paths: paths, folderDates: dates)
                    units.append(unit)
                    more.append(.inside(unit, inside, isCompared: true))
                } else {
                    var items = BothSides<SeenItem?>(left: nil, right: nil)
                    items[side] = SeenItem(item)
                    rows.append(FolderCompareOutcome.Row(status: .only(side), paths: paths, items: items))
                }
            }
        }
        if !rows.isEmpty || !units.isEmpty {
            locked {
                $0.outcome.rows += rows
                $0.outcome.units += units
            }
        }
        queue.push(more)
    }

    /// 한 줄로 합칠 폴더의 안. 양쪽에 다 있으면(패키지) 서로 다른지도 본다.
    private func lookInside(_ unit: FolderCompareUnit, _ paths: BothSides<String?>, isCompared: Bool) {
        var folders = BothSides<Contents?>(left: nil, right: nil)
        var tallies = BothSides(left: FolderTally(), right: FolderTally())
        for side in FolderCompareSide.allCases {
            guard let path = paths[side] else { continue }
            guard let folder = read(path, on: side) else {
                unit.markIncomplete()
                continue
            }
            folders[side] = folder
            for (indices, isListed) in [(folder.compared, true), (folder.ignored, false)] {
                for index in indices where !folder.items[index].isDirectory {
                    tallies[side].add(folder.items[index], isCompared: isCompared && isListed)
                }
            }
        }
        var differs = false
        var pending: [PendingContent] = []
        var more: [Work] = []

        /// 짝이 없는 하위 폴더. 안의 파일을 세기만 한다.
        func descend(_ side: FolderCompareSide, _ indices: [Int], isListed: Bool = true) {
            guard let folder = folders[side] else { return }
            for index in indices where folder.items[index].isDirectory {
                let path = folder.childPath(index)
                if isOutside(folder.items[index], path, side) { continue }
                var inside = BothSides<String?>(left: nil, right: nil)
                inside[side] = path
                more.append(.inside(unit, inside, isCompared: isCompared && isListed))
            }
        }

        if let left = folders.left, let right = folders.right {
            let matches = match(BothSides(left: left, right: right))
            differs = !matches.onlyLeft.isEmpty || !matches.onlyRight.isEmpty
            for pair in matches.pairs {
                let paths = BothSides(left: left.childPath(pair.left), right: right.childPath(pair.right))
                let items = BothSides(left: left.items[pair.left], right: right.items[pair.right])
                switch verdict(items, paths) {
                case .same:
                    break
                case .folders:
                    if isOutside(items.left, paths.left, .left) || isOutside(items.right, paths.right, .right) { continue }
                    more.append(.inside(unit, paths.map { $0 }, isCompared: isCompared))
                case .different(.datesDiffer):
                    pending.append(PendingContent(paths: paths, size: items.left.size))
                case .different:
                    differs = true
                    descend(.left, [pair.left])
                    descend(.right, [pair.right])
                }
            }
            descend(.left, matches.onlyLeft)
            descend(.right, matches.onlyRight)
        } else {
            for side in FolderCompareSide.allCases { descend(side, folders[side]?.compared ?? []) }
        }
        for side in FolderCompareSide.allCases { descend(side, folders[side]?.ignored ?? [], isListed: false) }
        unit.add(tallies, differs: differs, pending: pending)
        queue.push(more)
    }

    private func match(_ contents: BothSides<Contents>) -> FolderCompareNames.Matches {
        var matches = FolderCompareNames.match(
            contents.map { folder in folder.compared.map { folder.names[$0] } }, ignoringCase: rules.ignoresCase)
        // 거른 목록에서의 위치를 폴더에서의 위치로 바꾼다.
        matches.pairs = matches.pairs.map {
            BothSides(left: contents.left.compared[$0.left], right: contents.right.compared[$0.right])
        }
        matches.onlyLeft = matches.onlyLeft.map { contents.left.compared[$0] }
        matches.onlyRight = matches.onlyRight.map { contents.right.compared[$0] }
        return matches
    }
}
