import Foundation

/// 분할 뷰와 탭 막대의 좌표 계산. 뷰가 비율과 픽셀 사이를 오갈 때 쓴다.
public enum PaneGeometry {
    /// 비율대로 나눈 각 칸의 길이(포인트). 경계는 정수로 반올림하되 마지막 칸이 끝까지 닿게 해
    /// 합이 항상 `available`과 같다. `available`이 0 이하이면 모두 0.
    public static func lengths(fractions: [Double], available: Double) -> [Double] {
        guard !fractions.isEmpty else { return [] }
        guard available > 0, available.isFinite else { return Array(repeating: 0, count: fractions.count) }

        let total = fractions.reduce(0, +)
        let weights = total > 0 ? fractions.map { $0 / total } : fractions.map { _ in 1 / Double(fractions.count) }
        var edges: [Double] = [0]
        var cumulative = 0.0
        for (index, weight) in weights.enumerated() {
            cumulative += weight
            let isLast = index == weights.count - 1
            let edge = isLast ? available : min(max((cumulative * available).rounded(), edges[edges.count - 1]), available)
            edges.append(edge)
        }
        return zip(edges.dropFirst(), edges).map { $0 - $1 }
    }

    /// 각 칸의 길이에서 비율을 구한다. 합이 0이면 균등하게 나눈다.
    public static func fractions(lengths: [Double]) -> [Double] {
        guard !lengths.isEmpty else { return [] }
        let cleaned = lengths.map { $0.isFinite && $0 > 0 ? $0 : 0 }
        let total = cleaned.reduce(0, +)
        guard total > 0 else { return Array(repeating: 1 / Double(lengths.count), count: lengths.count) }
        return cleaned.map { $0 / total }
    }

    /// 두 비율 목록이 사실상 같은지. 같으면 뷰를 다시 배치하지 않는다(끌기 중 되먹임을 막는다).
    public static func sameFractions(_ lhs: [Double], _ rhs: [Double], tolerance: Double = 0.001) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { abs($0 - $1) <= tolerance }
    }

    /// 탭 막대에서 `x`에 놓으면 들어갈 위치(0...탭 수). 중심이 `x`보다 왼쪽인 탭의 개수다.
    public static func insertionIndex(at x: Double, tabMidpoints: [Double]) -> Int {
        tabMidpoints.filter { $0 < x }.count
    }
}
