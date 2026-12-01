import Foundation

/// 분할 비율 계산. 결과는 항상 개수가 맞고, 합이 1이며, 각 값이 최소값 이상이다.
enum PaneFractions {
    static func equal(count: Int) -> [Double] {
        guard count > 0 else { return [] }
        return Array(repeating: 1.0 / Double(count), count: count)
    }

    /// 개수가 다르면 균등하게 나눈다. 음수·NaN·무한대는 0으로 본다. 합이 0이면 균등하게 나눈다.
    /// 합을 1로 맞춘 뒤 각 값을 최소값 이상으로 올리고, 모자란 만큼은 나머지에서 비율대로 덜어 낸다.
    static func normalized(
        _ values: [Double],
        count: Int,
        minimum: Double = PaneSplit.minimumFraction
    ) -> [Double] {
        guard count > 0 else { return [] }
        guard values.count == count else { return equal(count: count) }

        let cleaned = values.map { $0.isFinite && $0 > 0 ? $0 : 0 }
        let total = cleaned.reduce(0, +)
        guard total > 0, total.isFinite else { return equal(count: count) }
        return clamped(cleaned.map { $0 / total }, minimum: minimum)
    }

    /// 합이 1인 값들을 받아 최소값 아래인 것을 최소값으로 고정하고, 나머지를 원래 비율대로 다시 나눈다.
    /// 고정할 값이 더 생기지 않을 때까지 반복한다(많아야 개수만큼).
    private static func clamped(_ values: [Double], minimum: Double) -> [Double] {
        let count = values.count
        let floor = min(max(minimum, 0), 1.0 / Double(count))
        var pinned = Set<Int>()

        while true {
            let free = values.indices.filter { !pinned.contains($0) }
            let freeTotal = free.reduce(0) { $0 + values[$1] }
            let budget = 1 - floor * Double(pinned.count)
            var result = Array(repeating: floor, count: count)
            var pinnedMore = false

            for index in free {
                let share = freeTotal > 0 ? values[index] / freeTotal * budget : budget / Double(free.count)
                if share < floor {
                    pinned.insert(index)
                    pinnedMore = true
                }
                result[index] = share
            }
            if !pinnedMore { return result }
        }
    }
}
