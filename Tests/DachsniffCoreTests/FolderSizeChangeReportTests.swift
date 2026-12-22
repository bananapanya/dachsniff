import Testing
import Foundation
@testable import DachsniffCore

@Suite struct FolderSizeChangeReportTests {
    private let home = "/Users/me"

    private func report(
        _ past: [String: Int64], _ current: [String: Int64], unreadableBefore: [String] = [], unreadableNow: [String] = []
    ) throws -> FolderSizeChangeReport {
        try #require(FolderSizeChangeReport.compute(
            from: sizeSample(past, unreadable: unreadableBefore), to: sizeSample(current, unreadable: unreadableNow),
            home: home, isPackage: { $0.hasSuffix(".app") || $0.hasSuffix(".photoslibrary") }))
    }

    /// 줄마다 "경로 ±MB".
    private func lines(_ report: FolderSizeChangeReport) -> [String] {
        report.rows.map { "\($0.path.replacingOccurrences(of: home, with: "~")) \($0.change / 1_000_000)" }
    }

    @Test func showsTheFolderThatGrewInsteadOfItsParents() throws {
        let report = try report(["/Users/me/Downloads/a": 100], ["/Users/me/Downloads/a": 100, "/Users/me/Downloads/b": 500])
        #expect(lines(report) == ["~/Downloads 500"])
        #expect(report.totalChange == 500_000_000)
        #expect(report.otherChange == 0)
        #expect(report.rows[0].currentSize == 600_000_000)
        #expect(report.rows[0].separateFolders.isEmpty)
    }

    @Test func descendsToTheFewFoldersThatChanged() throws {
        let report = try report(
            ["/Users/me/Work/A/x": 10, "/Users/me/Work/B/x": 10, "/Users/me/Work/C/x": 10],
            ["/Users/me/Work/A/x": 310, "/Users/me/Work/B/x": 60, "/Users/me/Work/C/x": 15])
        #expect(lines(report) == ["~/Work/A 300", "~/Work/B 50"])
        #expect(report.otherChange == 5_000_000)
    }

    @Test func keepsTheRestOfAFolderAsItsOwnRow() throws {
        let report = try report(
            ["/Users/me/Work/A/x": 10], ["/Users/me/Work/A/x": 310, "/Users/me/Work/big.zip": 100, "/Users/me/Work/B/y": 15])
        #expect(lines(report) == ["~/Work/A 300", "~/Work 115"])
        #expect(report.rows[1].separateFolders == ["/Users/me/Work/A"])
        // 크기에서도 따로 보인 폴더의 몫을 뺀다.
        #expect(report.rows[1].currentSize == 115_000_000)
    }

    @Test func showsASpreadChangeAsOneFolder() throws {
        var past: [String: Int64] = [:], current: [String: Int64] = [:]
        for year in 2010..<2020 {
            past["/Users/me/Movies/여행/\(year)/a"] = 10
            current["/Users/me/Movies/여행/\(year)/a"] = 40
        }
        #expect(try lines(report(past, current)) == ["~/Movies/여행 300"])

        // 하나가 대부분이면 그 폴더를 보인다.
        current["/Users/me/Movies/여행/2019/b"] = 1_000
        let focused = try report(past, current)
        #expect(lines(focused).first == "~/Movies/여행/2019 1030")
        #expect(focused.rows.count == 10)
    }

    @Test func doesNotOpenFoldersThatMeanOneThing() throws {
        let files = [
            "/Applications/Xcode.app/Contents/Developer/x", "/Users/me/.ollama/models/x", "/Users/me/web/node_modules/react/x",
            "/Users/me/Library/Containers/com.docker.docker/Data/x", "/Users/me/Library/Caches/Google/Chrome/x",
            "/Users/me/Library/Application Support/Slack/Cache/x", "/Users/me/Pictures/사진 보관함.photoslibrary/originals/x",
        ]
        let sizes = Dictionary(uniqueKeysWithValues: zip(files, stride(from: 700, to: 0, by: -100).map(Int64.init)))
        let report = try report([:], sizes)
        #expect(lines(report) == [
            "/Applications/Xcode.app 700", "~/.ollama 600", "~/web/node_modules 500", "~/Library/Containers/com.docker.docker 400",
            "~/Library/Caches/Google 300", "~/Library/Application Support/Slack 200", "~/Pictures/사진 보관함.photoslibrary 100",
        ])
        #expect(report.rows.map(\.isPackage) == [true, false, false, false, false, false, true])
    }

    /// 합이 그대로인 홈과 라이브러리 안에서도 늘고 준 폴더를 찾는다.
    @Test func looksInsideHomeAndLibraryEvenWhenTheTotalIsUnchanged() throws {
        let report = try report(
            ["/Users/me/Downloads/a": 500, "/Users/me/Library/Caches/A/x": 300, "/Users/me/Library/Mail/x": 1],
            ["/Users/me/Movies/a": 500, "/Users/me/Library/Caches/A/x": 1, "/Users/me/Library/Mail/x": 300])
        #expect(Set(lines(report)) == ["~/Downloads -500", "~/Movies 500", "~/Library/Caches/A -299", "~/Library/Mail 299"])
        #expect(report.totalChange == 0)
    }

    /// 담는 그릇인 폴더의 작은 변화는 고루 퍼져 있어도 통째로 숨지 않고 모인다.
    @Test func gathersSmallChangesInTheFolderAbove() throws {
        var current: [String: Int64] = [:]
        for app in 0..<10 { current["/Applications/App\(app).app/x"] = 5 }
        for folder in 0..<3 { current["/Users/me/Library/Logs\(folder)/x"] = 8 }
        let report = try report([:], current)
        #expect(lines(report) == ["/Applications 50", "~/Library 24"])
        #expect(report.otherChange == 0)
    }

    /// 시동 디스크 전체를 가리키는 줄은 쓸모가 없다. 합만 따로 알린다.
    @Test func keepsWhatIsLeftOfTheWholeDiskOutOfTheRows() throws {
        let report = try report([:], ["/opt/a/x": 15, "/usr/b/x": 15, "/Users/me/Movies/m": 100])
        #expect(lines(report) == ["~/Movies 100"])
        #expect(report.otherChange == 30_000_000)
    }

    @Test func showsShrinkingAndDeletedFolders() throws {
        let report = try report(
            ["/Users/me/Old/a": 900, "/Users/me/Work/a": 500, "/Users/me/Work/b/x": 1],
            ["/Users/me/Work/a": 100, "/Users/me/Work/b/x": 1])
        #expect(lines(report) == ["~/Old -900", "~/Work -400"])
        #expect(report.rows[0].currentSize == nil)
        #expect(report.rows[1].currentSize == 101_000_000)
        #expect(report.totalChange == -1_300_000_000)
    }

    @Test func reportsTheDeepestRecordedFolder() throws {
        let report = try report([:], ["/Users/me/a/b/c/d/e/f/g/h/x": 80])
        #expect(lines(report) == ["~/a/b/c/d/e/f 80"])
    }

    /// 권한을 새로 얻어 처음 센 폴더는 커진 것이 아니다. 반대로 권한을 잃은 폴더도 줄어든 것이 아니다.
    @Test func ignoresFoldersThatWereUnreadableInEitherRecord() throws {
        let documents = "/Users/me/Documents"
        let gained = try report(
            ["/Users/me/Downloads/a": 10], ["/Users/me/Downloads/a": 60, documents + "/x": 5_000, documents + "/y/z": 900],
            unreadableBefore: [documents, documents + "/y", "/Users/me/없는 폴더"])
        #expect(lines(gained) == ["~/Downloads 50"])
        #expect(gained.totalChange == 50_000_000)

        let lost = try report([documents + "/x": 5_000], ["/Users/me/Downloads/a": 60], unreadableNow: [documents])
        #expect(lines(lost) == ["~/Downloads 60"])
        #expect(lost.totalChange == 60_000_000)
    }

    @Test func doesNotCompareDifferentCoverage() {
        let past = sizeSample(["/a/x": 1], coverage: "c1"), current = sizeSample(["/a/x": 100], coverage: "c2")
        #expect(FolderSizeChangeReport.compute(from: past, to: current, home: home, isPackage: { _ in false }) == nil)
    }

    @Test func carriesDatesAndFreeSpace() throws {
        let past = sizeSample([:], date: Date(timeIntervalSince1970: 100), availableBytes: 7)
        let current = sizeSample([:], date: Date(timeIntervalSince1970: 200), availableBytes: 5)
        let report = try #require(FolderSizeChangeReport.compute(from: past, to: current, home: home, isPackage: { _ in false }))
        #expect(report == FolderSizeChangeReport(
            pastDate: past.date, currentDate: current.date, totalChange: 0, rows: [], pastAvailableBytes: 7, currentAvailableBytes: 5))
    }

    /// 어떤 나무에서도 줄은 겹치지 않고, 모두 더하면 전체 변화다.
    @Test func rowsNeverOverlapAndAddUpToTheTotal() throws {
        var generator = SystemRandomNumberGenerator()
        let names = ["Library", "Caches", "Containers", ".git", "node_modules", "A.app", "a", "b", "c", "d", "e", "f"]
        for _ in 0..<60 {
            var past: [String: Int64] = [:], current: [String: Int64] = [:]
            for file in 0..<120 {
                var path = Bool.random(using: &generator) ? home : ""
                for _ in 0..<Int.random(in: 1...9, using: &generator) { path += "/" + names.randomElement(using: &generator)! }
                past[path + "/file\(file)"] = Int64.random(in: 0...60, using: &generator)
                current[path + "/file\(file)"] = Int64.random(in: 0...60, using: &generator)
            }
            let (before, after) = (sizeSample(past), sizeSample(current))
            let report = try #require(FolderSizeChangeReport.compute(
                from: before, to: after, home: home, isPackage: { $0.hasSuffix(".app") }))
            let sizesBefore = Dictionary(uniqueKeysWithValues: zip(before.paths, before.sizes))
            let sizesAfter = Dictionary(uniqueKeysWithValues: zip(after.paths, after.sizes))
            let changes = Dictionary(uniqueKeysWithValues: report.rows.map { ($0.path, $0.change) })
            let sizes = Dictionary(uniqueKeysWithValues: report.rows.map { ($0.path, $0.currentSize ?? 0) })
            #expect(changes.count == report.rows.count)
            #expect(report.totalChange == (sizesAfter["/"] ?? 0) - (sizesBefore["/"] ?? 0))
            #expect(changes["/"] == nil)
            for row in report.rows {
                let below = report.rows.map(\.path).filter { $0 != row.path && CanonicalPath.isSameOrDescendant($0, of: row.path) }
                #expect(Set(row.separateFolders) == Set(below))
                let whole = (sizesAfter[row.path] ?? 0) - (sizesBefore[row.path] ?? 0)
                #expect(row.change == whole - below.reduce(0) { $0 + changes[$1]! })
                let size = (sizesAfter[row.path] ?? 0) - below.reduce(0) { $0 + sizes[$1]! }
                #expect(row.currentSize == (size < FolderSizeSample.minimumSize ? nil : size))
                #expect(abs(row.change) >= FolderSizeChangeReport.minimumChange)
            }
        }
    }
}
