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
}
