import Foundation

/// 폴더 비교에서 이름을 거르고 짝짓는 규칙.
enum FolderCompareNames {
    /// 어디에 있든 비교하지 않는 항목. macOS와 NAS(Synology, QNAP)가 저마다 만들어 두는 것이라 양쪽이 늘 다르다.
    private static let ignored: Set<String> = [".DS_Store", "._.DS_Store", "@eaDir", ".@__thumb"]

    /// 볼륨의 맨 위에만 있는 관리용 항목. 다른 디스크로 옮길 내용이 아니다.
    private static let ignoredAtVolumeRoot: Set<String> = [
        ".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems", ".DocumentRevisions-V100", ".MobileBackups",
        ".apdisk", ".com.apple.timemachine.donotpresent", "$RECYCLE.BIN", "System Volume Information", "lost+found",
        "#recycle", "#snapshot", "@Recycle", "@Recently-Snapshot",
    ]

    /// 상대 경로의 어느 부분이라도 macOS나 NAS가 스스로 만들고 고치는 항목인지. 속성을 담는 `._이름`도 넣는다.
    static func isSystemItem(_ path: String) -> Bool {
        let names = path.split(separator: "/").map(String.init)
        return names.contains { ignored.contains($0) || $0.hasPrefix("._") } || names.first.map(ignoredAtVolumeRoot.contains) == true
    }

    /// 비교할 항목인지. 이름마다 순서대로 돌려준다.
    /// - Parameter hidesAttributeFiles: 한쪽이라도 확장 속성을 `._이름` 파일에 두는 볼륨인지. 그러면 본 항목이 옆에 있는
    ///   `._이름`은 본 항목을 따라다니는 것이라 따로 비교하지 않는다.
    static func isCompared(_ names: [String], atVolumeRoot: Bool, hidesAttributeFiles: Bool) -> [Bool] {
        var owners: Set<String>?
        return names.map { name in
            if ignored.contains(name) || atVolumeRoot && ignoredAtVolumeRoot.contains(name) { return false }
            guard hidesAttributeFiles, name.utf8.starts(with: "._".utf8) else { return true }
            let known = owners ?? Set(names)
            owners = known
            return !known.contains(String(decoding: name.utf8.dropFirst(2), as: UTF8.self))
        }
    }

    struct Matches: Equatable {
        var pairs: [BothSides<Int>] = []
        var onlyLeft: [Int] = []
        var onlyRight: [Int] = []
    }

    /// 같은 이름끼리 짝짓는다. 결과는 배열 안의 위치다.
    /// 한글 자모를 합쳐 쓰는지 나눠 쓰는지(NFC, NFD)는 볼륨마다 다르므로 무시한다(`String`의 비교가 그렇다).
    /// - Parameter ignoringCase: 한쪽이라도 대소문자를 구분하지 않는 볼륨인지. 그러면 대소문자만 다른 이름도 같은 항목이다.
    static func match(_ names: BothSides<[String]>, ignoringCase: Bool) -> Matches {
        var matches = Matches()
        var rest = BothSides(left: Array(names.left.indices), right: Array(names.right.indices))

        func pairUp<Key: Hashable>(_ key: (String) -> Key) {
            guard !rest.left.isEmpty, !rest.right.isEmpty else { return }
            var waiting = [Key: Int](minimumCapacity: rest.right.count)
            var unmatched = BothSides<[Int]>(left: [], right: [])
            for index in rest.right where waiting.updateIfMissing(index, forKey: key(names.right[index])) == false {
                unmatched.right.append(index)
            }
            for index in rest.left {
                if let other = waiting.removeValue(forKey: key(names.left[index])) {
                    matches.pairs.append(BothSides(left: index, right: other))
                } else {
                    unmatched.left.append(index)
                }
            }
            unmatched.right += waiting.values
            rest = BothSides(left: unmatched.left, right: unmatched.right.sorted())
        }

        // 정규화를 구분하는 볼륨에는 눈으로 같은 두 이름이 함께 있을 수 있다. 그때만 바이트까지 같은 것끼리 먼저 짝짓는다.
        if hasLookalikes(names.left) || hasLookalikes(names.right) { pairUp { Array($0.utf8) } }
        pairUp { $0 }
        if ignoringCase { pairUp { $0.lowercased() } }
        matches.onlyLeft = rest.left
        matches.onlyRight = rest.right
        return matches
    }

    private static func hasLookalikes(_ names: [String]) -> Bool {
        // 영문 이름뿐이면 확인할 것이 없다.
        guard names.contains(where: { $0.utf8.contains { $0 >= 0x80 } }) else { return false }
        return Set(names).count < names.count
    }
}

private extension Dictionary {
    /// 키가 없을 때만 넣는다. 넣었으면 true.
    mutating func updateIfMissing(_ value: Value, forKey key: Key) -> Bool {
        if self[key] != nil { return false }
        self[key] = value
        return true
    }
}
