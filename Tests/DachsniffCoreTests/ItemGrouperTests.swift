import Testing
import Foundation
@testable import DachsniffCore

@Suite struct ItemGrouperTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    /// 2026-11-30 15:00 (서울).
    private var now: Date { date(2026, 11, 30, 15) }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func item(_ name: String, folder: Bool = false, size: Int64? = nil,
                      modified: Date? = nil, created: Date? = nil, kind: String? = nil) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: folder,
                 size: size, modifiedAt: modified, createdAt: created, kind: kind)
    }

    private func group(_ items: [FileItem], _ grouping: Grouping, key: SortKey = .name,
                       ascending: Bool = true) -> [ItemSection] {
        ItemGrouper.sections(for: items, grouping: grouping, sortKey: key, ascending: ascending,
                             now: now, calendar: calendar)
    }

    private func summary(_ sections: [ItemSection]) -> [String] {
        sections.map { "\($0.title): " + $0.items.map(\.name).joined(separator: ",") }
    }

    // MARK: - 없음

    @Test func noGroupingIsOneSectionWithFoldersFirst() {
        let items = [item("b.txt"), item("a", folder: true), item("a.txt")]

        let sections = group(items, .none)

        #expect(sections.count == 1)
        #expect(sections[0].title == "")
        #expect(sections[0].items.map(\.name) == ["a", "a.txt", "b.txt"])
    }

    @Test func emptyInputHasNoSections() {
        #expect(group([], .none).isEmpty)
        #expect(group([], .kind).isEmpty)
    }

    // MARK: - 종류

    @Test func kindGroupsAlphabeticallyWithUnknownLast() {
        let items = [
            item("z.txt", kind: "텍스트"), item("pic.png", kind: "이미지"),
            item("a.txt", kind: "텍스트"), item("mystery"), item("dir", folder: true, kind: "폴더"),
        ]

        let sections = group(items, .kind)

        #expect(summary(sections) == ["이미지: pic.png", "텍스트: a.txt,z.txt", "폴더: dir", "기타: mystery"])
    }

    @Test func kindDoesNotPutFoldersFirstInsideGroups() {
        let items = [item("b", folder: true, kind: "항목"), item("a", kind: "항목")]

        #expect(group(items, .kind)[0].items.map(\.name) == ["a", "b"])
    }

    @Test func kindOrderFlipsWhenSortedDescendingByKind() {
        let items = [item("a", kind: "가"), item("b", kind: "나"), item("c")]

        let sections = group(items, .kind, key: .kind, ascending: false)

        #expect(sections.map(\.title) == ["나", "가", "기타"])
    }

    // MARK: - 날짜

    @Test func modifiedBucketsFollowFinder() {
        let items = [
            item("today", modified: date(2026, 11, 30, 0)),
            item("future", modified: date(2026, 12, 2)),
            item("yesterday", modified: date(2026, 11, 29, 23)),
            item("d2", modified: date(2026, 11, 28)),
            item("d7", modified: date(2026, 11, 23)),
            item("d8", modified: date(2026, 11, 22)),
            item("d30", modified: date(2026, 10, 31)),
            item("d31", modified: date(2026, 10, 30)),
            item("jan", modified: date(2026, 1, 15)),
            item("y2025a", modified: date(2025, 12, 31)),
            item("y2025b", modified: date(2025, 1, 1)),
            item("y2020", modified: date(2020, 6, 1)),
            item("nodate"),
        ]

        let sections = group(items, .modified, key: .modified, ascending: false)

        #expect(summary(sections) == [
            "오늘: future,today", "어제: yesterday", "지난 7일: d2,d7", "지난 30일: d8,d30",
            "10월: d31", "1월: jan", "2025년: y2025a,y2025b", "2020년: y2020", "날짜 없음: nodate",
        ])
    }

    /// 날짜를 하나씩 달력으로 따졌을 때와 같은 구간에 들어간다. 연초, 서머타임이 자정에 시작하는 곳도 본다.
    @Test(arguments: ["Asia/Seoul", "America/New_York", "America/Santiago", "Asia/Beirut"])
    func dateBucketsMatchTheCalendar(zone: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        for (year, month, day) in [(2026, 1, 1), (2026, 1, 20), (2026, 3, 31), (2026, 9, 7), (2026, 12, 22)] {
            let now = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9)))
            let today = calendar.dateComponents([.year, .month, .day], from: now)
            let dates = (0..<900).map { now.addingTimeInterval(-Double($0) * 11 * 3_600) }
            let items = dates.map { item("\($0.timeIntervalSince1970)", modified: $0) }
            let sections = ItemGrouper.sections(for: items, grouping: .modified, sortKey: .modified, ascending: false, now: now, calendar: calendar)
            #expect(sections.flatMap(\.items).count == items.count)
            for section in sections {
                for date in section.items.compactMap(\.modifiedAt) {
                    let parts = calendar.dateComponents([.year, .month, .day], from: date)
                    let noon = { (parts: DateComponents) in DateComponents(calendar: Calendar(identifier: .iso8601), timeZone: .gmt, year: parts.year, month: parts.month, day: parts.day, hour: 12).date! }
                    let expected = switch Int((noon(today).timeIntervalSince(noon(parts)) / 86_400).rounded()) {
                    case 0: "오늘"
                    case 1: "어제"
                    case 2...7: "지난 7일"
                    case 8...30: "지난 30일"
                    default: parts.year == today.year ? "\(parts.month!)월" : "\(parts.year!)년"
                    }
                    #expect(section.title == expected, "\(zone) \(parts)")
                }
            }
        }
    }

    @Test func dayBoundaryUsesInjectedCalendarTimeZone() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // 서울 11/30 03:00 = UTC 11/29 18:00. 서울 기준으로는 오늘, UTC 기준으로는 어제.
        let items = [item("a", modified: date(2026, 11, 30, 3))]

        let seoul = ItemGrouper.sections(for: items, grouping: .modified, sortKey: .name, ascending: true,
                                         now: now, calendar: calendar)
        let london = ItemGrouper.sections(for: items, grouping: .modified, sortKey: .name, ascending: true,
                                          now: now, calendar: utc)

        #expect(seoul[0].title == "오늘")
        #expect(london[0].title == "어제")
    }

    @Test func createdUsesCreationDate() {
        let items = [item("a", modified: date(2020, 1, 1), created: date(2026, 11, 30))]

        #expect(group(items, .created).map(\.title) == ["오늘"])
    }

    @Test func dateSectionsFlipForAscendingDateSort() {
        let items = [item("new", modified: now), item("old", modified: date(2020, 1, 1)), item("none")]

        let sections = group(items, .modified, key: .modified, ascending: true)

        #expect(sections.map(\.title) == ["2020년", "오늘", "날짜 없음"])
    }

    @Test func dateSectionsStayNewestFirstWhenSortedByName() {
        let items = [item("a", modified: date(2020, 1, 1)), item("b", modified: now)]

        #expect(group(items, .modified, key: .name, ascending: false).map(\.title) == ["오늘", "2020년"])
    }

    @Test func itemsInsideSectionFollowSort() {
        let items = [
            item("a", modified: date(2026, 11, 30, 1)),
            item("b", modified: date(2026, 11, 30, 9)),
            item("c", modified: date(2026, 11, 30, 5)),
        ]

        #expect(group(items, .modified, key: .modified, ascending: false)[0].items.map(\.name) == ["b", "c", "a"])
        #expect(group(items, .modified, key: .modified, ascending: true)[0].items.map(\.name) == ["a", "c", "b"])
    }

    @Test func sectionIdsAreStable() {
        let items = [item("a", modified: now, kind: "x")]

        #expect(group(items, .modified)[0].id == group(items, .modified)[0].id)
        #expect(group(items, .modified)[0].id != group(items, .kind)[0].id)
    }

    // MARK: - 크기

    @Test func sizeBucketsLargestFirst() {
        let items = [
            item("empty", size: 0), item("tiny", size: 1), item("edge", size: 100_000),
            item("kb", size: 100_001), item("mb", size: 5_000_000), item("big", size: 500_000_000),
            item("huge", size: 5_000_000_000), item("folder", folder: true),
        ]

        let sections = group(items, .size, key: .size, ascending: false)

        #expect(summary(sections) == [
            "1GB 초과: huge", "1GB 이하: big", "10MB 이하: mb", "1MB 이하: kb",
            "100KB 이하: edge,tiny", "0바이트: empty", "크기 없음: folder",
        ])
    }

    @Test func sizeSectionsFlipWhenAscending() {
        let items = [item("s", size: 10), item("l", size: 5_000_000_000), item("n")]

        let sections = group(items, .size, key: .size, ascending: true)

        #expect(sections.map(\.title) == ["100KB 이하", "1GB 초과", "크기 없음"])
        #expect(sections.map { $0.items.map(\.name) } == [["s"], ["l"], ["n"]])
    }
}
