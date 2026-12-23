import Foundation

/// 추이 그래프의 세로축(크기).
///
/// 큰 폴더의 1% 변화도 보이게 0에서 시작하지 않을 수 있다. 대신 눈금마다 값을 적고, 거의 그대로인 크기가 크게 출렁이는 것처럼
/// 보이지 않게 축의 폭을 가장 큰 값의 `minimumSpan` 아래로 줄이지 않는다.
public struct FolderSizeAxis: Equatable {
    static let minimumSpan = 0.02
    /// 가장 작은 값이 가장 큰 값의 이 비율보다 작으면 0에서 시작한다.
    static let zeroRatio = 0.4
    private static let maximumIntervals: Int64 = 4
    /// 다른 크기와 같게 적는다. 숫자와 단위를 한국어에서는 붙이고 영어에서는 띄운다.
    private static let unitSpace = BrowserStatusText.bytes(5_000_000).contains(where: \.isWhitespace) ? " " : ""

    /// 아래에서 위로. 첫 눈금과 마지막 눈금이 축의 양 끝이다.
    public let ticks: [Int64]
    private let step: Int64

    public var lower: Int64 { ticks[0] }
    public var upper: Int64 { ticks[ticks.count - 1] }

    public init(sizes: [Int64]) {
        let high = max(sizes.max() ?? 0, FolderSizeSample.minimumSize)
        var low = max(sizes.min() ?? 0, 0)
        if Double(low) < Double(high) * Self.zeroRatio { low = 0 }
        let missing = Int64(Double(high) * Self.minimumSpan) - (high - low)
        // 모자란 폭은 위아래로 나눈다.
        let bottom = missing > 0 ? low - missing / 2 : low
        let top = missing > 0 ? high + missing / 2 : high
        let step = Self.step(from: bottom, to: top)
        self.step = step
        ticks = Array(stride(from: bottom / step * step, through: (top + step - 1) / step * step, by: Int64.Stride(step)))
    }

    /// 1, 2, 5에 10을 거듭 곱한 값 가운데 눈금이 너무 많아지지 않는 가장 작은 것.
    private static func step(from low: Int64, to high: Int64) -> Int64 {
        var scale: Int64 = 1
        while true {
            for step in [scale, 2 * scale, 5 * scale] where (high + step - 1) / step - low / step <= maximumIntervals { return step }
            scale *= 10
        }
    }

    /// 0(아래 끝)에서 1(위 끝).
    public func position(of size: Int64) -> Double {
        Double(size - lower) / Double(upper - lower)
    }

    /// 이웃한 눈금이 같은 글자가 되지 않게 필요한 만큼만 소수를 적고, 소수가 길어지면 작은 단위를 쓴다. 예: "84.5 GB".
    public func label(_ tick: Int64) -> String {
        guard tick != 0 else { return "0" }
        for (unit, name) in [(1_000_000_000_000 as Int64, "TB"), (1_000_000_000, "GB")] where upper >= unit {
            guard let digits = (0...2).first(where: { step * [1, 10, 100][$0] % unit == 0 }) else { continue }
            return String(format: "%.\(digits)f", Double(tick) / Double(unit)) + Self.unitSpace + name
        }
        return String(format: "%g", Double(tick) / 1_000_000) + Self.unitSpace + "MB"
    }
}

/// 추이 그래프의 가로축(날짜). 기록의 간격이 고르지 않으므로 자리는 날짜에 비례한다.
public struct FolderSizeDayAxis: Equatable {
    /// 이보다 길면(일) 날짜 대신 달을 적는다.
    static let monthThreshold = 92

    public let first: CalendarDay
    public let last: CalendarDay
    /// 글자를 적을 날(오래된 날부터).
    public let ticks: [CalendarDay]
    private let showsMonths: Bool

    /// - Parameter limit: 글자를 몇 개까지 적을 수 있는지.
    public init(from first: CalendarDay, to last: CalendarDay, limit: Int) {
        self.first = first
        self.last = last
        let span = first.days(until: last)
        showsMonths = span > Self.monthThreshold
        if showsMonths {
            let months = (1...).lazy.map { first.firstOfMonth(adding: $0) }.prefix { $0 <= last }
            let all = Array(months)
            let step = [1, 2, 3, 6].first { (all.count + $0 - 1) / $0 <= limit } ?? 12
            // 최근 달부터 센다.
            ticks = all.reversed().enumerated().filter { $0.offset % step == 0 }.map(\.element).reversed()
        } else {
            let step = [1, 2, 3, 7, 14, 28].first { span / $0 + 1 <= limit } ?? max(span, 1)
            ticks = stride(from: 0, through: span, by: step).map { last.adding(days: -$0) }.reversed()
        }
    }

    /// 0(처음)에서 1(마지막).
    public func position(of day: CalendarDay) -> Double {
        let span = first.days(until: last)
        return span == 0 ? 1 : Double(first.days(until: day)) / Double(span)
    }

    /// 예: "12월 15일". 달을 적을 때는 "11월", 해가 바뀐 뒤 처음 적는 달은 "2026년 1월".
    public func label(_ day: CalendarDay) -> String {
        guard showsMonths else { return "\(day.month)월 \(day.day)일" }
        let startsYear = day.month == 1 || (day.year != ticks.first?.year && day == ticks.first { $0.year == day.year })
        return (startsYear ? "\(day.year)년 " : "") + "\(day.month)월"
    }
}
