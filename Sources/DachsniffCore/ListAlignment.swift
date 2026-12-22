import Foundation

/// 거의 같은 두 목록을 나란히 훑어 제자리에 있는 것을 짝짓는다.
/// 큰 폴더에서는 항목마다 비교용 키를 만드는 것이 비싸므로, 짝짓지 못한 몇 개만 키로 맞추는 데 쓴다.
enum ListAlignment {
    /// 어긋난 곳에서 이만큼 떨어진 데까지 다시 맞는 자리를 찾는다.
    private static let reach = 512
    /// 다시 맞는 자리를 이만큼 못 찾으면 순서가 바뀐 목록으로 보고 그만 훑는다.
    private static let maxMisses = 32

    /// 짝짓지 못한 항목의 위치. 짝지은 항목은 서로 같고(`==`), 두 목록에서 순서도 같다.
    static func unmatched<Element: Equatable>(_ old: [Element], _ new: [Element]) -> (old: [Int], new: [Int]) {
        var rest: (old: [Int], new: [Int]) = ([], [])
        var i = 0, j = 0, misses = 0
        while i < old.count, j < new.count, misses < maxMisses {
            if old[i] == new[j] {
                i += 1
                j += 1
                continue
            }
            let gap = gap(old[i...], new[j...])
            if gap == nil { misses += 1 }
            let (skippedOld, skippedNew) = gap ?? (1, 1)
            rest.old.append(contentsOf: i..<i + skippedOld)
            rest.new.append(contentsOf: j..<j + skippedNew)
            i += skippedOld
            j += skippedNew
        }
        rest.old.append(contentsOf: i..<old.count)
        rest.new.append(contentsOf: j..<new.count)
        return rest
    }

    /// 두 목록이 다시 맞을 때까지 건너뛸 개수: 지워짐, 끼워짐, 제자리에서 바뀜 중 가장 가까운 것.
    private static func gap<Element: Equatable>(_ old: ArraySlice<Element>, _ new: ArraySlice<Element>) -> (Int, Int)? {
        let i = old.startIndex, j = new.startIndex
        for length in 1...reach {
            let hasOld = i + length < old.endIndex, hasNew = j + length < new.endIndex
            if hasOld, old[i + length] == new[j] { return (length, 0) }
            if hasNew, old[i] == new[j + length] { return (0, length) }
            if hasOld, hasNew, old[i + length] == new[j + length] { return (length, length) }
            if !hasOld, !hasNew { return nil }
        }
        return nil
    }
}
