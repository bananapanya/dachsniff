import Testing
import Foundation
@testable import DachsniffCore

@Suite struct FolderSizeTrendTests {
    private typealias Subject = FolderSizeTrend.Subject

    private let home = "/Users/me"
    private let today = Date(timeIntervalSince1970: 1_797_940_800)

    private func sample(_ days: Int, _ megabytes: [String: Int64], unreadable: [String] = [], coverage: String = "c1") -> FolderSizeSample {
        sizeSample(megabytes, date: today.addingTimeInterval(Double(-days) * 86_400), coverage: coverage, unreadable: unreadable)
    }

    /// `samples`(오래된 것부터)의 마지막이 지금이다. 값은 "며칠 전: MB".
    private func trend(of subject: Subject, _ samples: [FolderSizeSample]) throws -> [Int: Int64] {
        let trends = try trends(of: [subject], samples)
        let trend = try #require(trends[subject])
        return points(trend)
    }

    private func trends(of subjects: [Subject], _ samples: [FolderSizeSample]) throws -> [Subject: FolderSizeTrend] {
        let tree = try TemporaryTree("trend")
        let store = FolderSizeHistoryStore(directory: tree.url("sizes"), timeZone: TimeZone(secondsFromGMT: 0)!)
        for sample in samples.dropLast() { try store.save(sample) }
        let current = try #require(samples.last)
        return try #require(store.trends(of: subjects, to: current))
    }

    private func points(_ trend: FolderSizeTrend) -> [Int: Int64] {
        let day = CalendarDay(today, timeZone: TimeZone(secondsFromGMT: 0)!)
        #expect(trend.points.map(\.day) == trend.points.map(\.day).sorted())
        return Dictionary(uniqueKeysWithValues: trend.points.map { ($0.day.days(until: day), $0.size / 1_000_000) })
    }

    private func folder(_ path: String, minus separateFolders: [String] = []) -> Subject {
        .folder(path, separateFolders: separateFolders)
    }

    @Test func followsAFolderAndTheWholeOverUnevenDays() throws {
        let samples = [
            sample(30, ["/Users/me/a/x": 10, "/opt/x": 5]), sample(7, ["/Users/me/a/x": 40, "/opt/x": 5]),
            sample(0, ["/Users/me/a/x": 90, "/opt/x": 5]),
        ]
        #expect(try trend(of: folder("/Users/me/a"), samples) == [30: 10, 7: 40, 0: 90])
        #expect(try trend(of: .everything, samples) == [30: 15, 7: 45, 0: 95])
    }

    /// 기록에 없는 폴더는 없었거나 작았던 것이다.
    @Test func aMissingFolderIsZero() throws {
        let samples = [sample(3, ["/b/x": 9]), sample(2, ["/a/x": 50, "/b/x": 9]), sample(0, ["/b/x": 9])]
        #expect(try trend(of: folder("/a"), samples) == [3: 0, 2: 50, 0: 0])
    }

    @Test func todaysRecordIsReplacedAndOtherRangesAreSkipped() throws {
        let samples = [
            sample(3, ["/a/x": 1_000], coverage: "c2"), sample(2, ["/a/x": 20]), sample(0, ["/a/x": 30]), sample(0, ["/a/x": 35]),
        ]
        #expect(try trend(of: folder("/a"), samples) == [2: 20, 0: 35])
    }

    @Test func theRestLeavesOutTheSeparateFolders() throws {
        let samples = [
            sample(2, ["/w/a/b/x": 100, "/w/a/y": 10, "/w/z": 3]), sample(0, ["/w/a/b/x": 500, "/w/a/y": 60, "/w/z": 4]),
        ]
        #expect(try trend(of: folder("/w", minus: ["/w/a"]), samples) == [2: 3, 0: 4])
        // 겹친 폴더의 몫을 두 번 빼지 않는다.
        #expect(try trend(of: folder("/w", minus: ["/w/a/b", "/w/a"]), samples) == [2: 3, 0: 4])
        #expect(try trend(of: folder("/w/a", minus: ["/w/a/b"]), samples) == [2: 10, 0: 60])
    }

    // MARK: - 읽지 못한 폴더

    @Test func aFolderThatCouldNotBeReadHasNoPoint() throws {
        let samples = [
            sample(3, ["/a/b/x": 40]), sample(2, ["/c/x": 1], unreadable: ["/a"]), sample(1, ["/c/x": 1], unreadable: ["/a/b"]),
            sample(0, ["/a/b/x": 40]),
        ]
        #expect(try trend(of: folder("/a/b"), samples) == [3: 40, 0: 40])
        // "/a/b"만 읽지 못한 날의 "/a"는 지금 크기로 채운다.
        #expect(try trend(of: folder("/a"), samples) == [3: 40, 1: 40, 0: 40])
        #expect(try trend(of: .everything, samples) == [3: 40, 2: 41, 1: 41, 0: 40])
    }

    /// 시동 디스크의 권한 없는 폴더처럼 늘 읽지 못하는 것 때문에 전체의 점을 잃으면 안 된다.
    @Test func foldersThatAreNeverReadableDoNotHideTheirParents() throws {
        let never = ["/private/var/db/secret", "/none"]
        let samples = [sample(9, ["/a/x": 10], unreadable: never), sample(1, ["/a/x": 20], unreadable: never), sample(0, ["/a/x": 70], unreadable: never)]
        #expect(try trend(of: .everything, samples) == [9: 10, 1: 20, 0: 70])
    }

    /// 지금 읽지 못하는 폴더는 모든 날에서 빼야 오늘 갑자기 줄어든 것처럼 보이지 않는다.
    @Test func aFolderUnreadableNowIsLeftOutOfEveryDay() throws {
        let samples = [
            sample(2, ["/h/p/x": 500, "/h/y": 10]), sample(1, ["/h/p/x": 600, "/h/y": 12]), sample(0, ["/h/y": 15], unreadable: ["/h/p"]),
        ]
        #expect(try trend(of: folder("/h"), samples) == [2: 10, 1: 12, 0: 15])
        #expect(try trend(of: folder("/h/p"), samples) == [2: 500, 1: 600])
    }

    /// 지금 크기로 채우면 없던 오르내림이 생기는 날은 뺀다.
    @Test func aDayIsLeftOutWhenTheUnreadFolderHasChangedSince() throws {
        let samples = [
            sample(5, ["/h/y": 10], unreadable: ["/h/p"]), sample(4, ["/h/y": 10], unreadable: ["/h/p"]), sample(3, ["/h/p/x": 100, "/h/y": 10]),
            sample(2, ["/h/y": 10], unreadable: ["/h/p"]), sample(1, ["/h/p/x": 390, "/h/y": 10]), sample(0, ["/h/p/x": 400, "/h/y": 10]),
        ]
        #expect(try trend(of: folder("/h"), samples) == [3: 110, 2: 410, 1: 400, 0: 410])
        // 읽지 못한 폴더가 따로 있는 줄이면 나머지에는 상관없다.
        #expect(try trend(of: folder("/h", minus: ["/h/p"]), samples) == [5: 10, 4: 10, 3: 10, 2: 10, 1: 10, 0: 10])
        #expect(try trend(of: folder("/h", minus: ["/h/p/q"]), samples).keys.sorted() == [0, 1, 2, 3])
    }

    /// 점이 있는 날은 언제나 그날과 비교한 표의 변화와 맞는다.
    @Test func agreesWithTheTableOnEveryDay() throws {
        var generator = SystemRandomNumberGenerator()
        let files = ["Work/A/x", "Work/A/deep/y", "Work/B/z", "Work/n", "Movies/m", "Library/Caches/Google/c", "Library/Developer/d"]
            .map { home + "/" + $0 } + ["/opt/homebrew/q"]
        let folders = ["Work/A", "Work/A/deep", "Work", "Movies", "Library/Developer"].map { home + "/" + $0 } + ["/private/secret"]
        for _ in 0..<40 {
            let samples = [20, 9, 5, 2, 1, 0].map { days in
                let unreadable = folders.filter { _ in Int.random(in: 0..<8, using: &generator) == 0 }
                let readable = files.filter { file in !unreadable.contains { CanonicalPath.isSameOrDescendant(file, of: $0) } }
                return sample(
                    days, Dictionary(uniqueKeysWithValues: readable.map { ($0, Int64.random(in: 1...300, using: &generator)) }), unreadable: unreadable)
            }
            let current = samples[5]
            for past in samples.dropLast() {
                let report = try #require(FolderSizeChangeReport.compute(from: past, to: current, home: home, isPackage: { _ in false }))
                let trends = try trends(of: [.everything] + report.rows.map(\.trendSubject), samples)
                let day = CalendarDay(past.date, timeZone: TimeZone(secondsFromGMT: 0)!)
                for (subject, change) in [(.everything, report.totalChange)] + report.rows.map({ ($0.trendSubject, $0.change) }) {
                    let trend = try #require(trends[subject])
                    guard let point = trend.point(on: day) else { continue }
                    #expect(trend.points.last.map { $0.size - point.size } == change)
                }
                for row in report.rows { #expect(trends[row.trendSubject]?.points.last?.size == row.currentSize ?? 0) }
            }
        }
    }

    // MARK: - 읽기

    @Test func brokenRecordsAreSkippedAndCancellingStops() throws {
        let tree = try TemporaryTree("trend-broken")
        let store = FolderSizeHistoryStore(directory: tree.url("sizes"), timeZone: TimeZone(secondsFromGMT: 0)!)
        for days in [3, 2, 1] { try store.save(sample(days, ["/a/x": 10])) }
        try Data("깨진 파일".utf8).write(to: tree.url("sizes/2026-12-20.c1.sizes"))
        let current = sample(0, ["/a/x": 20])
        let trend = try #require(store.trends(of: [.everything], to: current)?[.everything])
        #expect(points(trend) == [3: 10, 1: 10, 0: 20])

        var checks = 0
        #expect(store.trends(of: [.everything], to: current) { checks += 1; return checks == 2 } == nil)
        #expect(checks == 2)
    }

    /// 1년치를 읽는 시간. `DACHSNIFF_TREND_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter readsAYearOfRecords`
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DACHSNIFF_TREND_BENCH"] != nil)) func readsAYearOfRecords() throws {
        let tree = try TemporaryTree("trend-bench")
        let store = FolderSizeHistoryStore(directory: tree.url("sizes"), timeZone: TimeZone(secondsFromGMT: 0)!)
        // 홈과 라이브러리처럼 깊이 7 안팎, 경로 80~100자인 폴더 3만 개.
        let paths = (0..<30).flatMap { app in (0..<10).flatMap { part in (0..<100).map { item in
            "/Users/someone/Library/Application Support/com.example.application-\(app)/데이터 \(part)/component-\(item * 7919 % 10_007)"
        } } }
        func sample(_ days: Int) -> FolderSizeSample {
            var sizes: [String: Int64] = [:]
            for (index, path) in paths.enumerated() {
                let size = Int64(1_000_000 + (index * 7_919 + days * 104_729) % 90_000_000)
                var folder: String? = path
                while let next = folder {
                    sizes[next, default: 0] += size
                    folder = CanonicalPath.parent(of: next)
                }
            }
            return FolderSizeSample(
                date: today.addingTimeInterval(Double(-days) * 86_400), coverage: "c1",
                unreadable: (0..<200).map { "/private/var/db/secret-\($0)" } + (days % 5 == 0 ? ["/Users/someone/Documents"] : []),
                folders: sizes.map { ($0.key, $0.value) })
        }
        for days in Array(1...30) + Array(stride(from: 37, to: 380, by: 7)) { try store.save(sample(days)) }
        let current = sample(0)
        let subjects = [Subject.everything] + (0..<100).map { folder(paths[$0 * 300]) }
        let count = store.entries(now: today).count
        func milliseconds(_ work: () -> Void) -> Int {
            let start = DispatchTime.now()
            work()
            return Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }
        let reading = milliseconds {
            for entry in store.entries(now: today) { autoreleasepool { _ = store.sample(for: entry) } }
        }
        var trends: [Subject: FolderSizeTrend] = [:]
        let total = milliseconds { trends = store.trends(of: subjects, to: current) ?? [:] }
        print("trends of \(subjects.count) over \(count) records of \(current.paths.count) folders: \(total) ms (reading alone: \(reading) ms)")
        #expect(trends[.everything]?.points.count == count + 1)
    }
}

@Suite struct FolderSizeTrendAxisTests {
    private let gigabyte: Int64 = 1_000_000_000

    @Test func smallChangesOfABigFolderStayVisible() {
        let axis = FolderSizeAxis(sizes: [100 * gigabyte, 101 * gigabyte])
        #expect(axis.lower > 0)
        #expect(axis.position(of: 101 * gigabyte) - axis.position(of: 100 * gigabyte) >= 0.3)
        #expect(Set(axis.ticks.map(axis.label)).count == axis.ticks.count)
    }

    /// 거의 그대로인 크기가 오르내리는 것처럼 보이지 않는다.
    @Test func noiseLooksFlat() {
        let axis = FolderSizeAxis(sizes: [100 * gigabyte, 100 * gigabyte + 20_000_000])
        #expect(axis.position(of: 100 * gigabyte + 20_000_000) - axis.position(of: 100 * gigabyte) < 0.02)
    }

    @Test func bigChangesStartAtZero() {
        let axis = FolderSizeAxis(sizes: [9 * gigabyte, 27 * gigabyte])
        #expect(axis.ticks.map(axis.label) == ["0", "10 GB", "20 GB", "30 GB"])
        #expect(FolderSizeAxis(sizes: [0, 0]).lower == 0)
        #expect(FolderSizeAxis(sizes: []).upper > 0)
    }

    @Test func everySizeFitsBetweenAFewDistinctTicks() {
        for high in [1, 999, 1_000, 1_001, 84_100, 999_900, 1_240_000, 7_777_777] as [Int64] {
            for ratio in [0, 0.3, 0.5, 0.9, 0.985, 1] {
                let sizes = [Int64(Double(high * 1_000_000) * ratio), high * 1_000_000]
                let axis = FolderSizeAxis(sizes: sizes)
                #expect((2...5).contains(axis.ticks.count))
                #expect(sizes.allSatisfy { (0...1).contains(axis.position(of: $0)) })
                #expect(Set(axis.ticks.map(axis.label)).count == axis.ticks.count, "\(axis.ticks.map(axis.label))")
            }
        }
    }

    @Test func daysArePlacedByDate() throws {
        let day = { try #require(CalendarDay(name: $0)) }
        let axis = try FolderSizeDayAxis(from: day("2026-12-02"), to: day("2026-12-22"), limit: 7)
        #expect(try axis.position(of: day("2026-12-12")) == 0.5)
        #expect(axis.ticks.map(axis.label) == [4, 7, 10, 13, 16, 19, 22].map { "12월 \($0)일" })
        #expect(try FolderSizeDayAxis(from: day("2026-12-19"), to: day("2026-12-22"), limit: 7).ticks.count == 4)
    }

    @Test func longSpansNameTheMonths() throws {
        let day = { try #require(CalendarDay(name: $0)) }
        let year = try FolderSizeDayAxis(from: day("2025-12-22"), to: day("2026-12-22"), limit: 7)
        #expect(year.ticks.map(year.label) == ["2월", "4월", "6월", "8월", "10월", "12월"])
        let across = try FolderSizeDayAxis(from: day("2026-08-10"), to: day("2027-03-05"), limit: 4)
        #expect(across.ticks.map(across.label) == ["9월", "11월", "2027년 1월", "3월"])
        let single = try FolderSizeDayAxis(from: day("2026-12-22"), to: day("2026-12-22"), limit: 7)
        #expect(single.ticks.count == 1 && single.position(of: single.last) == 1)
    }
}

/// 그래프에서 짚은 기록의 문구.
@Suite struct FolderSizeTrendPointTextTests {
    @Test func saysHowMuchChangedSinceThePreviousRecord() {
        let today = CalendarDay(Date())
        func point(_ days: Int, _ size: Int64) -> FolderSizeTrend.Point { .init(day: today.adding(days: days), size: size) }
        let trend = FolderSizeTrend(points: [point(-9, 100_000_000), point(-2, 100_000_000), point(0, 60_000_000)])
        func text(_ index: Int) -> String {
            FolderSizeHistoryText.point(trend.points[index], after: trend.previous(of: trend.points[index]), today: today)
        }
        #expect(text(0) == FolderSizeHistoryText.point(trend.points[0], today: today))
        #expect(text(1).hasSuffix(" · 직전 기록과 같음"))
        #expect(text(2).hasSuffix(" · 직전 기록보다 −\(BrowserStatusText.bytes(40_000_000))"))
        #expect(trend.previous(of: point(-5, 1)) == nil)
    }
}
