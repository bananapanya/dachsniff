import Foundation

/// 두 기록을 견준 결과: 어느 폴더가 얼마나 커지고 작아졌는지.
///
/// 폴더 하나가 커지면 그 위의 폴더도 모두 같은 만큼 커진다. 그대로 늘어놓으면 한 변화가 여러 번 보이므로, 변화가 있는
/// 폴더까지 내려가 겹치지 않는 줄로 나눈다(`FolderSizeChangeWalk`). 모든 줄의 `change`에 `otherChange`를 더하면 `totalChange`다.
public struct FolderSizeChangeReport: Equatable {
    public struct Row: Equatable {
        public let path: String
        /// 이 줄의 변화(바이트).
        public let change: Int64
        /// 이 줄의 지금 크기. 폴더가 없어졌거나 기록하는 크기(`FolderSizeSample.minimumSize`)보다 작으면 nil.
        public let currentSize: Int64?
        /// 이 폴더 안에서 따로 줄을 둔 폴더. 그 몫은 `change`와 `currentSize`에서 빠져 있다. 비어 있으면 폴더 전체다.
        public let separateFolders: [String]
        /// 앱이나 사진 보관함처럼 파일로 보이는 폴더.
        public let isPackage: Bool

        public init(path: String, change: Int64, currentSize: Int64?, separateFolders: [String] = [], isPackage: Bool = false) {
            self.path = path
            self.change = change
            self.currentSize = currentSize
            self.separateFolders = separateFolders
            self.isPackage = isPackage
        }
    }

    /// 이보다 작은 변화는 따로 줄을 두지 않는다.
    public static let minimumChange: Int64 = 20_000_000

    public let pastDate: Date
    public let currentDate: Date
    /// 센 폴더 전체의 변화.
    public let totalChange: Int64
    /// 변화가 큰 것부터.
    public let rows: [Row]
    /// 시동 디스크에 남은 공간.
    public let pastAvailableBytes: Int64?
    public let currentAvailableBytes: Int64?

    /// 어느 줄에도 들지 않은(여러 곳의 작은) 변화의 합.
    public var otherChange: Int64 { rows.reduce(totalChange) { $0 - $1.change } }

    public init(
        pastDate: Date, currentDate: Date, totalChange: Int64, rows: [Row],
        pastAvailableBytes: Int64? = nil, currentAvailableBytes: Int64? = nil
    ) {
        self.pastDate = pastDate
        self.currentDate = currentDate
        self.totalChange = totalChange
        self.rows = rows
        self.pastAvailableBytes = pastAvailableBytes
        self.currentAvailableBytes = currentAvailableBytes
    }

    /// 센 범위(`coverage`)가 다르면 견줄 수 없어 nil. 폴더 수만 개를 훑으므로 백그라운드에서 부른다.
    /// - Parameters:
    ///   - home: 사용자의 홈 폴더(실제 경로).
    ///   - isPackage: 파일로 보이는 폴더인지. 변화가 큰 폴더만 묻는다.
    public static func compute(
        from past: FolderSizeSample, to current: FolderSizeSample, home: String,
        minimumChange: Int64 = minimumChange, isPackage: @escaping (String) -> Bool
    ) -> FolderSizeChangeReport? {
        guard past.coverage == current.coverage else { return nil }
        var tree = FolderSizeChangeTree(past: past, current: current)
        for path in Set(past.unreadable).union(current.unreadable) { tree.ignoreChange(of: path) }
        var walk = FolderSizeChangeWalk(tree: tree, home: home, minimumChange: minimumChange, isPackage: isPackage)
        for root in tree.roots { _ = walk.visit(root) }
        return FolderSizeChangeReport(
            pastDate: past.date, currentDate: current.date,
            totalChange: tree.roots.reduce(0) { $0 + tree.nodes[$1].change },
            rows: walk.rows.sorted { (abs($0.change), $1.path) > (abs($1.change), $0.path) },
            pastAvailableBytes: past.availableBytes, currentAvailableBytes: current.availableBytes)
    }
}
