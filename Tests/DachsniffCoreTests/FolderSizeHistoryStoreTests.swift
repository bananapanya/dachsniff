import Testing
import Foundation
@testable import DachsniffCore

@Suite struct CalendarDayTests {
    @Test func readsOnlyRealDates() {
        #expect(CalendarDay(name: "2026-12-22")?.name == "2026-12-22")
        #expect(CalendarDay(name: "2028-02-29") != nil)
        for name in ["2026-02-29", "2026-13-01", "2026-1-01", "26-01-01", "2026-01-01x", "2026/01/01", "", "+026-01-01"] {
            #expect(CalendarDay(name: name) == nil, "\(name)")
        }
    }

    @Test func dayFollowsTheTimeZone() throws {
        let seoul = try #require(TimeZone(identifier: "Asia/Seoul"))
        let date = Date(timeIntervalSince1970: 1_797_953_400)
        #expect(CalendarDay(date, timeZone: TimeZone(secondsFromGMT: 0)!).name == "2026-12-22")
        #expect(CalendarDay(date.addingTimeInterval(9 * 3600), timeZone: TimeZone(secondsFromGMT: 0)!) == CalendarDay(date, timeZone: seoul))
    }

    @Test func countsDaysAcrossMonthsYearsAndDaylightSaving() throws {
        let day = { try #require(CalendarDay(name: $0)) }
        #expect(try day("2026-12-15").days(until: day("2026-12-22")) == 7)
        #expect(try day("2026-12-31").days(until: day("2027-01-01")) == 1)
        #expect(try day("2026-03-01").days(until: day("2026-04-01")) == 31)
        #expect(try day("2026-12-22").days(until: day("2026-12-20")) == -2)
        #expect(try day("2026-12-09") < day("2026-12-10"))
    }

    @Test func weeksStartOnMonday() throws {
        let week = { try #require(CalendarDay(name: $0)).week }
        #expect(try week("2026-12-21") == week("2026-12-27"))
        #expect(try week("2026-12-28") == week("2027-01-03"))
        #expect(try week("2026-12-27") + 1 == week("2026-12-28"))
    }
}

@Suite struct FolderSizeHistoryStoreTests {
    private let tree: TemporaryTree
    private let store: FolderSizeHistoryStore
    private let utc = TimeZone(secondsFromGMT: 0)!

    init() throws {
        tree = try TemporaryTree("history-store")
        store = FolderSizeHistoryStore(directory: tree.url("sizes"), timeZone: utc)
    }

    /// 2026-12-22 정오에서 `days`일 전.
    private func date(daysAgo days: Int, hours: Double = 0) -> Date {
        Date(timeIntervalSince1970: 1_797_940_800 + hours * 3600 - Double(days) * 86_400)
    }

    private func save(daysAgo days: Int, coverage: String = "c1", megabytes: Int64 = 5) throws {
        try store.save(sizeSample(["/a/x": megabytes], date: date(daysAgo: days), coverage: coverage))
    }

    private func ages(now: Date? = nil) -> [Int] {
        let now = now ?? date(daysAgo: 0)
        return store.entries(now: now).map { $0.day.days(until: store.day(of: now)) }
    }

    @Test func startsEmptyWithoutMakingAFolder() {
        #expect(store.entries(now: Date()).isEmpty)
        #expect(!store.hasSample(on: Date(), coverage: "c1"))
        #expect(!FileManager.default.fileExists(atPath: tree.fullPath("sizes")))
    }

    @Test func savesOneRecordPerDay() throws {
        try save(daysAgo: 0, megabytes: 5)
        try save(daysAgo: 1)
        try save(daysAgo: 0, megabytes: 9)
        let entries = store.entries(now: date(daysAgo: 0))
        #expect(entries.map(\.day.name) == ["2026-12-21", "2026-12-22"])
        #expect(store.sample(for: try #require(entries.last))?.sizes.first == 9_000_000)
        #expect(store.hasSample(on: date(daysAgo: 0, hours: 11), coverage: "c1"))
        #expect(!store.hasSample(on: date(daysAgo: 0, hours: 12), coverage: "c1"))
        #expect(!store.hasSample(on: date(daysAgo: 2), coverage: "c1"))
    }

    /// 제외 폴더를 바꾼 날에는 새 범위로 다시 기록해야 다음 날부터 견줄 수 있다.
    @Test func newCoverageReplacesTheRecordOfTheDay() throws {
        try save(daysAgo: 1, coverage: "c1")
        try save(daysAgo: 0, coverage: "c1")
        #expect(!store.hasSample(on: date(daysAgo: 0), coverage: "c2"))
        try save(daysAgo: 0, coverage: "c2")
        #expect(store.entries(now: date(daysAgo: 0)).map(\.coverage) == ["c1", "c2"])
    }

    @Test func ignoresBrokenForeignAndFutureFiles() throws {
        try save(daysAgo: 1)
        try save(daysAgo: 0)
        let broken = try #require(store.entries(now: date(daysAgo: 0)).last)
        try Data("깨진 파일".utf8).write(to: tree.url("sizes/2026-12-22.c1.sizes"))
        for name in ["메모.txt", ".DS_Store", "2026-12-20.sizes", "2026-12-20.c1.json", "2026-02-31.c1.sizes", "2031-01-01.c1.sizes"] {
            try Data().write(to: tree.url("sizes/" + name))
        }
        #expect(store.sample(for: broken) == nil)
        #expect(ages() == [1, 0])
        store.prune(now: date(daysAgo: 0))
        #expect(FileManager.default.fileExists(atPath: tree.fullPath("sizes/메모.txt")))
    }

    @Test func aRecordRenamedToAnotherCoverageIsNotTrusted() throws {
        try save(daysAgo: 0)
        try tree.move("sizes/2026-12-22.c1.sizes", "sizes/2026-12-22.c2.sizes")
        #expect(store.sample(for: try #require(store.entries(now: date(daysAgo: 0)).first)) == nil)
    }

    @Test func pruningKeepsDaysThenWeeksForAYear() throws {
        // 날마다 기록하고 정리하기를 400일 되풀이한다.
        for day in (0..<400).reversed() {
            try save(daysAgo: day)
            store.prune(now: date(daysAgo: day))
        }
        let ages = ages()
        #expect(Array(ages.suffix(31)) == Array((0...30).reversed()))
        let weekly = Array(ages.dropLast(31))
        #expect(weekly.allSatisfy { (31...365).contains($0) })
        #expect(zip(weekly, weekly.dropFirst()).allSatisfy { $0 - $1 == 7 })
        #expect((47...49).contains(weekly.count))
        // 주의 첫날(월요일)이 남는다.
        #expect(weekly.allSatisfy { (22 - $0 - 21) % 7 == 0 })
    }

    @Test func pruningKeepsOneRecordPerCoverageInAWeek() throws {
        for (day, coverage) in [(50, "c1"), (49, "c1"), (48, "c2"), (47, "c2")] { try save(daysAgo: day, coverage: coverage) }
        store.prune(now: date(daysAgo: 0))
        #expect(store.entries(now: date(daysAgo: 0)).map(\.coverage) == ["c1", "c2"])
    }

    @Test func suggestsTheRecordClosestToAWeekAgo() throws {
        func suggested(_ ages: [Int]) throws -> Int? {
            let today = store.day(of: date(daysAgo: 0))
            return ages.map { FolderSizeHistoryStore.Entry(day: store.day(of: date(daysAgo: $0)), coverage: "c1") }
                .closestToAWeekAgo(from: today)?.day.days(until: today)
        }
        #expect(try suggested([30, 9, 8, 6, 1]) == 8)
        #expect(try suggested([30, 7, 6]) == 7)
        #expect(try suggested([3, 2, 1]) == 3)
        #expect(try suggested([40, 1]) == 1)
        #expect(try suggested([]) == nil)
    }
}

@Suite struct FolderSizeHistoryTextTests {
    private let today = CalendarDay(name: "2026-12-22")!

    @Test func namesTheDay() {
        func text(_ name: String) -> String { FolderSizeHistoryText.day(CalendarDay(name: name)!, today: today) }
        #expect(text("2026-12-15") == "12월 15일(7일 전)")
        #expect(text("2026-12-21") == "12월 21일(어제)")
        #expect(text("2025-12-22") == "2025년 12월 22일(365일 전)")
    }

    @Test func describesTheTotalChange() {
        let day = CalendarDay(name: "2026-12-15")!
        func text(_ change: Int64) -> String { FolderSizeHistoryText.headline(totalChange: change, since: day, today: today) }
        #expect(text(28_400_000_000) == "12월 15일(7일 전)보다 \(BrowserStatusText.bytes(28_400_000_000)) 늘었습니다")
        #expect(text(-28_400_000_000) == "12월 15일(7일 전)보다 \(BrowserStatusText.bytes(28_400_000_000)) 줄었습니다")
        #expect(text(-3_000_000) == "12월 15일(7일 전)과 전체 크기가 거의 같습니다")
    }

    @Test func signsChangesAndShowsFreeSpace() {
        let size = BrowserStatusText.bytes(1_200_000_000)
        #expect(FolderSizeHistoryText.change(1_200_000_000) == "+" + size)
        #expect(FolderSizeHistoryText.change(-1_200_000_000) == "−" + size)
        #expect(FolderSizeHistoryText.available(past: 1_200_000_000, current: 1_200_000_000) == "남은 공간 \(size) → \(size)")
        #expect(FolderSizeHistoryText.available(past: nil, current: 1_200_000_000) == "남은 공간 " + size)
        #expect(FolderSizeHistoryText.available(past: nil, current: nil) == nil)
    }
}
