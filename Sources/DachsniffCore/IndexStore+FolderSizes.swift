import Foundation

extension IndexStore {
    // MARK: - 폴더 크기 합

    /// 자기 몫의 할당 크기. 폴더는 0, 파일은 할당 크기(음수는 0).
    func ownAllocated(_ index: Int) -> Int64 {
        flags[index] & EntryFlags.directory.rawValue != 0 ? 0 : max(allocated[index], 0)
    }

    /// `start`와 그 위 폴더들의 합에 `delta`를 더한다. 루트에서 멈춘다(루트는 다른 루트에 더하지 않는다).
    func addToAncestors(from start: ID, _ delta: Int64) {
        guard delta != 0 else { return }
        var current = start
        while current != Self.none {
            let index = Int(current)
            subtreeAllocated[index] &+= delta
            if flags[index] & EntryFlags.directory.rawValue != 0 { sizeChanges?.insert(current) }
            if flags[index] & EntryFlags.root.rawValue != 0 { break }
            current = parent[index]
        }
    }

    /// 모든 항목의 `subtreeAllocated`를 처음부터 센다(스냅숏을 읽었을 때). 연결이 고리를 이루면(깨진 파일) nil.
    ///
    /// 루트부터 앞쪽 순서(부모가 자식보다 먼저)로 늘어놓고, 거꾸로 돌며 자기 합을 부모에 더한다.
    /// 칸 번호 순서는 쓰지 않는다: 칸은 다시 쓰이고 항목은 옮겨지므로 부모가 자식보다 뒤 번호일 수 있다.
    func computeSubtreeTotals() -> [Int64]? {
        let none = Self.none
        let directory = EntryFlags.directory.rawValue
        let root = EntryFlags.root.rawValue
        let count = flags.count
        var totals = [Int64](repeating: 0, count: count)
        var order: [ID] = []
        order.reserveCapacity(count)
        var cyclic = false
        parent.withUnsafeBufferPointer { parent in
        firstChild.withUnsafeBufferPointer { firstChild in
        nextSibling.withUnsafeBufferPointer { nextSibling in
        allocated.withUnsafeBufferPointer { allocated in
        flags.withUnsafeBufferPointer { flags in
        totals.withUnsafeMutableBufferPointer { totals in
            var stack: [ID] = roots
            while let id = stack.popLast() {
                guard order.count < count else { cyclic = true; return }
                order.append(id)
                let index = Int(id)
                if flags[index] & directory == 0 {
                    totals[index] = max(allocated[index], 0)
                }
                var child = firstChild[index]
                while child != none {
                    guard stack.count + order.count <= count else { cyclic = true; return }
                    stack.append(child)
                    child = nextSibling[Int(child)]
                }
            }
            for id in order.reversed() {
                let index = Int(id)
                let up = parent[index]
                guard up != none, flags[index] & root == 0 else { continue }
                totals[Int(up)] &+= totals[index]
            }
        }}}}}}
        return cyclic ? nil : totals
    }

}
