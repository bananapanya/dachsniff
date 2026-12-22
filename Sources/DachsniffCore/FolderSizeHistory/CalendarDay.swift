import Foundation

/// 달력의 하루(그레고리력). 시각과 시간대는 없다. 기록 파일의 이름이 되고, 날짜 사이의 간격과 주를 센다.
public struct CalendarDay: Hashable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int

    /// `date`가 `timeZone`에서 며칠인지.
    public init(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(date, in: Self.calendar(timeZone))
    }

    /// `yyyy-MM-dd`. 형식이 다르거나 달력에 없는 날이면 nil.
    public init?(name: String) {
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [4, 2, 2], name.utf8.allSatisfy({ $0 == UInt8(ascii: "-") || (48...57).contains($0) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        self.init(date, in: Self.utc)
        // 2월 31일 같은 날은 달력이 3월로 넘긴다.
        guard self.name == name else { return nil }
    }

    private init(_ date: Date, in calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 0
        month = parts.month ?? 0
        day = parts.day ?? 0
    }

    public var name: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// `other`까지 며칠인지. `other`가 더 앞선 날이면 음수.
    public func days(until other: CalendarDay) -> Int {
        other.number - number
    }

    /// `count`일 뒤. 음수면 앞선 날.
    public func adding(days count: Int) -> CalendarDay {
        CalendarDay(Date(timeIntervalSince1970: Double(number + count) * 86_400), in: Self.utc)
    }

    /// 이 달의 1일에서 `count`달 뒤의 1일.
    func firstOfMonth(adding count: Int = 0) -> CalendarDay {
        // `DateComponents`는 12를 넘거나 0 이하인 달을 해로 넘긴다.
        let date = Self.utc.date(from: DateComponents(year: year, month: month + count, day: 1))
        return date.map { CalendarDay($0, in: Self.utc) } ?? self
    }

    /// 월요일에 시작하는 주(ISO 8601)의 번호. 같은 주의 날은 값이 같다.
    var week: Int {
        // 1970년 1월 1일은 목요일이다.
        Int((Double(number + 3) / 7).rounded(.down))
    }

    /// 1970년 1월 1일부터 센 날수. UTC로 세므로 서머타임에 하루가 23시간이어도 어긋나지 않는다.
    private var number: Int {
        let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static let utc = calendar(TimeZone(secondsFromGMT: 0)!)

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
