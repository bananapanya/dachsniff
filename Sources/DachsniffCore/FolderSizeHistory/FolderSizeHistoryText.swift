import Foundation

/// "용량 변화" 창의 문구.
public enum FolderSizeHistoryText {
    /// 예: "12월 15일(7일 전)", "12월 21일(어제)". 해가 다르면 연도를 붙인다.
    public static func day(_ day: CalendarDay, today: CalendarDay) -> String {
        let date = (day.year == today.year ? "" : "\(day.year)년 ") + "\(day.month)월 \(day.day)일"
        switch day.days(until: today) {
        case 0: return date + "(오늘)"
        case 1: return date + "(어제)"
        case let count: return date + "(\(count)일 전)"
        }
    }

    /// 예: "12월 15일(7일 전)보다 28.4GB 늘었습니다". 따로 줄을 둘 만큼도 안 되는 변화는 같다고 본다.
    public static func headline(totalChange: Int64, since day: CalendarDay, today: CalendarDay) -> String {
        let since = self.day(day, today: today)
        guard abs(totalChange) >= FolderSizeChangeReport.minimumChange else { return since + "과 전체 크기가 거의 같습니다" }
        return since + "보다 \(BrowserStatusText.bytes(abs(totalChange))) " + (totalChange > 0 ? "늘었습니다" : "줄었습니다")
    }

    /// 예: "남은 공간 212.3GB → 184.1GB". 모르는 값은 빼고, 둘 다 모르면 nil.
    public static func available(past: Int64?, current: Int64?) -> String? {
        let known = [past, current].compactMap { $0 }.map(BrowserStatusText.bytes)
        return known.isEmpty ? nil : "남은 공간 " + known.joined(separator: " → ")
    }

    /// 부호를 붙인 크기. 예: "+12.3GB", "−1.2GB".
    public static func change(_ bytes: Int64) -> String {
        (bytes > 0 ? "+" : bytes < 0 ? "−" : "") + BrowserStatusText.bytes(abs(bytes))
    }

    // MARK: - 추이 그래프

    /// 그래프 옆에 보일 비교. 예: "12월 15일(7일 전) 84.1GB → 12월 22일(오늘) 112.5GB". 비교한 날의 크기를 모르면 지금만.
    public static func trend(from past: FolderSizeTrend.Point?, to last: FolderSizeTrend.Point, today: CalendarDay) -> String {
        [past, last].compactMap { $0 }.map { point($0, today: today) }.joined(separator: " → ")
    }

    /// 예: "12월 15일(7일 전) 84.1GB".
    public static func point(_ point: FolderSizeTrend.Point, today: CalendarDay) -> String {
        day(point.day, today: today) + " " + BrowserStatusText.bytes(point.size)
    }

    /// 마우스로 짚은 기록. 예: "12월 15일(7일 전) 84.1GB · 직전 기록보다 +3.2GB". 첫 기록이면 크기만.
    public static func point(_ point: FolderSizeTrend.Point, after previous: FolderSizeTrend.Point?, today: CalendarDay) -> String {
        let text = self.point(point, today: today)
        guard let previous else { return text }
        let change = point.size - previous.size
        return text + (change == 0 ? " · 직전 기록과 같음" : " · 직전 기록보다 \(self.change(change))")
    }

    /// 그래프를 보지 않고도 알 수 있게 처음, 가장 컸던 날, 마지막을 적는다.
    public static func trendSummary(_ trend: FolderSizeTrend, today: CalendarDay) -> String {
        guard let first = trend.points.first, let last = trend.points.last,
              let largest = trend.points.max(by: { $0.size < $1.size }) else { return "" }
        return "기록 \(trend.points.count)개. 처음 \(point(first, today: today)), 가장 클 때 \(point(largest, today: today)), "
            + "마지막 \(point(last, today: today))"
    }
}
