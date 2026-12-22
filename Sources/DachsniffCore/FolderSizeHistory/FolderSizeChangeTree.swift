import Foundation

/// 두 기록의 폴더를 한 나무로 합친 것.
struct FolderSizeChangeTree {
    struct Node {
        let path: String
        /// 기록에 없으면(작거나 없던 폴더) 0.
        fileprivate(set) var past: Int64 = 0
        fileprivate(set) var current: Int64?
        fileprivate(set) var parent: Int?
        fileprivate(set) var children: [Int] = []

        var change: Int64 { (current ?? 0) - past }
    }

    private(set) var nodes: [Node] = []
    private(set) var roots: [Int] = []
    private var positions: [String: Int] = [:]

    init(past: FolderSizeSample, current: FolderSizeSample) {
        nodes.reserveCapacity(current.paths.count)
        positions.reserveCapacity(current.paths.count)
        for (path, size) in zip(past.paths, past.sizes) { nodes[position(of: path)].past += size }
        for (path, size) in zip(current.paths, current.sizes) {
            let position = position(of: path)
            nodes[position].current = (nodes[position].current ?? 0) + size
        }
        for position in nodes.indices {
            if let parent = recordedParent(of: nodes[position].path) {
                nodes[position].parent = parent
                nodes[parent].children.append(position)
            } else {
                roots.append(position)
            }
        }
    }

    private mutating func position(of path: String) -> Int {
        if let known = positions[path] { return known }
        nodes.append(Node(path: path))
        positions[path] = nodes.count - 1
        return nodes.count - 1
    }

    private func recordedParent(of path: String) -> Int? {
        var path = path
        while let parent = CanonicalPath.parent(of: path) {
            if let position = positions[parent] { return position }
            path = parent
        }
        return nil
    }

    /// 읽지 못한 때가 있어 얼마나 변했는지 모르는 폴더. 그 안의 변화를 0으로 두고 그만큼을 상위 폴더에서도 뺀다.
    mutating func ignoreChange(of path: String) {
        guard let start = positions[path] else { return }
        let unknown = nodes[start].change
        var ancestor = nodes[start].parent
        while let position = ancestor {
            nodes[position].past += unknown
            ancestor = nodes[position].parent
        }
        var below = [start]
        while let position = below.popLast() {
            nodes[position].past = nodes[position].current ?? 0
            below += nodes[position].children
        }
    }
}

/// 나무를 내려가며 변화를 겹치지 않는 줄로 나눈다.
///
/// - 변화가 큰 하위 폴더가 몇 없으면(또는 하나가 대부분이면) 그 폴더로 내려가고, 나머지가 크면 이 폴더도 나머지만큼 한 줄로 적는다.
/// - 여러 하위 폴더에 고루 퍼졌으면 이 폴더를 통째로 한 줄로 적는다.
/// - 숨김 폴더, 패키지, 앱 하나의 데이터 폴더(`isOpaque`) 안으로는 내려가지 않는다. 안쪽 이름은 사용자에게 뜻이 없다.
/// - 홈이나 라이브러리처럼 담는 그릇인 폴더(`isStructural`)는 합이 그대로여도 늘 내려간다. 안에서 하나가 늘고 하나가 줄었을 수 있다.
struct FolderSizeChangeWalk {
    /// 변화가 큰 하위 폴더가 이보다 많으면 퍼진 변화로 본다.
    private static let focusLimit = 6
    /// 앱마다 폴더 하나를 두는 곳(`~/Library` 아래).
    private static let appDataFolders = ["Application Support", "Caches", "Containers", "Group Containers"]

    let tree: FolderSizeChangeTree
    let minimumChange: Int64
    let isPackage: (String) -> Bool
    private let home: String
    private let library: String
    private let appData: Set<String>
    private(set) var rows: [FolderSizeChangeReport.Row] = []

    init(tree: FolderSizeChangeTree, home: String, minimumChange: Int64, isPackage: @escaping (String) -> Bool) {
        self.tree = tree
        self.home = CanonicalPath.trimmed(home)
        self.minimumChange = minimumChange
        self.isPackage = isPackage
        library = self.home + "/Library"
        appData = Set(Self.appDataFolders.map { [library] in library + "/" + $0 })
    }

    /// `position`의 폴더와 그 아래를 줄로 나눈다. 어느 줄에도 넣지 못한 작은 변화를 돌려준다(상위 폴더의 나머지에 든다).
    mutating func visit(_ position: Int) -> Int64 {
        let node = tree.nodes[position]
        let structural = isStructural(node.path)
        let package = !structural && isPackage(node.path)
        let isClosed = package || (!structural && isOpaque(node.path))
        let large = isClosed ? [] : node.children.filter { abs(tree.nodes[$0].change) >= minimumChange }
        var visited = large
        if structural {
            visited += node.children.filter { abs(tree.nodes[$0].change) < minimumChange && isStructural(tree.nodes[$0].path) }
        } else if isSpread(large) {
            visited = []
        }
        var rest = node.change
        let first = rows.count
        for child in visited {
            rest -= tree.nodes[child].change - visit(child)
        }
        // 시동 디스크 전체의 나머지는 가리킬 폴더가 없으므로 줄로 두지 않는다.
        guard abs(rest) >= minimumChange, node.path != "/" else { return rest }
        let below = rows[first...]
        let size = below.reduce(node.current ?? 0) { $0 - ($1.currentSize ?? 0) }
        rows.append(.init(
            path: node.path, change: rest, currentSize: size < FolderSizeSample.minimumSize ? nil : size,
            separateFolders: below.map(\.path), isPackage: package))
        return 0
    }

    private func isSpread(_ children: [Int]) -> Bool {
        guard children.count > Self.focusLimit else { return false }
        let changes = children.map { abs(tree.nodes[$0].change) }
        return (changes.max() ?? 0) * 2 < changes.reduce(0, +)
    }

    /// `/`, 홈과 그 위, 최상위 폴더, 라이브러리와 그 바로 아래.
    private func isStructural(_ path: String) -> Bool {
        if CanonicalPath.isSameOrDescendant(home, of: path) || path == library { return true }
        guard let parent = CanonicalPath.parent(of: path) else { return true }
        return (parent == "/" || parent == library) && !isHidden(path)
    }

    private func isOpaque(_ path: String) -> Bool {
        isHidden(path) || CanonicalPath.lastComponent(of: path) == "node_modules"
            || CanonicalPath.parent(of: path).map(appData.contains) == true
    }

    private func isHidden(_ path: String) -> Bool {
        CanonicalPath.lastComponent(of: path).hasPrefix(".")
    }
}
