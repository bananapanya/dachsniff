import Foundation

/// 기록을 오래된 것부터 하나씩 받아 여러 폴더의 추이를 한꺼번에 만든다. 받은 기록은 들고 있지 않는다.
struct FolderSizeTrendBuilder {
    private struct Target {
        let subject: FolderSizeTrend.Subject
        /// 크기를 더할 폴더. 전체이면 지금 기록의 루트들.
        let folders: [String]
        /// 크기를 뺄 폴더. 서로 겹치지 않는다.
        let excluded: [String]
        /// 받은 기록마다 하나. 모르는 날은 nil.
        var points: [FolderSizeTrend.Point?] = []
    }

    /// 그날 읽지 못해 지금 크기로 채운 것. 다음에 읽힌 크기를 보고 점을 남길지 정한다.
    private struct Assumption {
        let folder: String
        let target: Int
        let point: Int
    }

    private let current: FolderSizeSample
    private let currentUnreadable: Set<String>
    private var targets: [Target]
    private var assumptions: [Assumption] = []

    init(subjects: [FolderSizeTrend.Subject], current: FolderSizeSample) {
        self.current = current
        currentUnreadable = Set(current.unreadable)
        targets = Set(subjects).map { subject in
            switch subject {
            case .everything:
                return Target(subject: subject, folders: Self.roots(of: current), excluded: [])
            case .folder(let path, let separateFolders):
                // 따로 둔 폴더 안에 또 따로 둔 폴더가 있으면 바깥 것의 크기에 이미 들어 있다.
                return Target(subject: subject, folders: [path], excluded: Self.outermost(of: Set(separateFolders)))
            }
        }
    }

    mutating func add(_ sample: FolderSizeSample, on day: CalendarDay) {
        let unreadable = Set(sample.unreadable)
        settleAssumptions(with: sample, unreadable)

        // 두 기록에 같은 크기로 남은 폴더는 채울 것이 없다. 늘 읽지 못하는 폴더가 대부분 그렇다.
        let gaps = Self.outermost(of: unreadable.union(currentUnreadable)).filter {
            !Self.isInside($0, currentUnreadable) || sample.size(of: $0) != current.size(of: $0)
        }
        for index in targets.indices {
            let target = targets[index]
            guard !target.folders.allSatisfy({ Self.isInside($0, unreadable) }) else {
                targets[index].points.append(nil)
                continue
            }
            var size = Self.size(of: target, in: sample)
            for gap in gaps where Self.counts(gap, in: target) {
                size += Self.size(of: gap, in: target, current) - Self.size(of: gap, in: target, sample)
                if !Self.isInside(gap, currentUnreadable) {
                    assumptions.append(Assumption(folder: gap, target: index, point: target.points.count))
                }
            }
            targets[index].points.append(.init(day: day, size: size))
        }
    }

    /// 지금 기록을 마지막 점으로 붙인다.
    mutating func finish(on day: CalendarDay) -> [FolderSizeTrend.Subject: FolderSizeTrend] {
        add(current, on: day)
        return Dictionary(uniqueKeysWithValues: targets.map { ($0.subject, FolderSizeTrend(points: $0.points.compactMap { $0 })) })
    }

    private mutating func settleAssumptions(with sample: FolderSizeSample, _ unreadable: Set<String>) {
        guard !assumptions.isEmpty else { return }
        let unknown = unreadable.filter { !Self.isInside($0, currentUnreadable) }
        var unsettled: [Assumption] = []
        for assumption in assumptions {
            // 안의 일부만 읽지 못했어도 이날의 크기로는 알 수 없다.
            guard !Self.isInside(assumption.folder, unknown),
                  !unknown.contains(where: { CanonicalPath.isSameOrDescendant($0, of: assumption.folder) }) else {
                unsettled.append(assumption)
                continue
            }
            let target = targets[assumption.target]
            let known = Self.size(of: assumption.folder, in: target, sample)
            let assumed = Self.size(of: assumption.folder, in: target, current)
            if abs(known - assumed) >= FolderSizeChangeReport.minimumChange { targets[assumption.target].points[assumption.point] = nil }
        }
        assumptions = unsettled
    }

    // MARK: - 크기

    private static func size(of target: Target, in sample: FolderSizeSample) -> Int64 {
        target.folders.reduce(0) { $0 + sample.size(of: $1) } - target.excluded.reduce(0) { $0 + sample.size(of: $1) }
    }

    /// `gap`이 `target`의 크기에 드는지. 폴더 자신은 채우지 않는다. 읽은 날의 크기를 그대로 보이고 읽지 못한 날은 뺀다.
    private static func counts(_ gap: String, in target: Target) -> Bool {
        target.folders != [gap] && target.folders.contains { CanonicalPath.isSameOrDescendant(gap, of: $0) }
            && !target.excluded.contains { CanonicalPath.isSameOrDescendant(gap, of: $0) }
    }

    /// `target`에 드는 폴더 `gap`의 크기 가운데 `target`에 드는 몫.
    private static func size(of gap: String, in target: Target, _ sample: FolderSizeSample) -> Int64 {
        target.excluded.reduce(sample.size(of: gap)) {
            CanonicalPath.isSameOrDescendant($1, of: gap) ? $0 - sample.size(of: $1) : $0
        }
    }

    // MARK: - 경로

    /// `path`가 `folders` 가운데 하나이거나 그 안에 있는지.
    private static func isInside(_ path: String, _ folders: Set<String>) -> Bool {
        var next: String? = path
        while let folder = next {
            if folders.contains(folder) { return true }
            next = CanonicalPath.parent(of: folder)
        }
        return false
    }

    /// 다른 것 안에 있는 폴더를 뺀 나머지.
    private static func outermost(of folders: Set<String>) -> [String] {
        folders.filter { folder in CanonicalPath.parent(of: folder).map { !isInside($0, folders) } ?? true }
    }

    private static func roots(of sample: FolderSizeSample) -> [String] {
        // 경로순이라 상위 폴더가 늘 먼저 나온다.
        sample.paths.reduce(into: []) { roots, path in
            if !roots.contains(where: { CanonicalPath.isSameOrDescendant(path, of: $0) }) { roots.append(path) }
        }
    }
}

extension FolderSizeSample {
    /// 기록에 없으면(작거나 없는 폴더) 0.
    func size(of path: String) -> Int64 {
        var low = 0, high = paths.count
        while low < high {
            let middle = (low + high) / 2
            if paths[middle] < path { low = middle + 1 } else { high = middle }
        }
        var size: Int64 = 0
        while low < paths.count, paths[low] == path {
            size += sizes[low]
            low += 1
        }
        return size
    }
}
