import Testing
import Foundation
@testable import FinderPlusCore

/// 성능 측정. 기본은 작은 크기로 빨리 돌고, `FINDERPLUS_BENCH=1`이면 목표 크기(검색 100만, 디스크 30만)로 잰다.
/// 시간으로 실패시키지 않는다(CI 기준이 아님). 결과는 표준 출력에 남긴다.
/// 릴리스 측정: `FINDERPLUS_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter QuickSearchBenchmark`
@Suite(.serialized) struct QuickSearchBenchmarkTests {
    private static let fullSize = ProcessInfo.processInfo.environment["FINDERPLUS_BENCH"] == "1"

    private static let words = [
        "report", "invoice", "IMG", "notes", "draft", "Final", "backup", "설계", "문서", "project",
        "data", "test", "main", "config", "README", "build", "cache", "log", "index", "사진",
    ]
    private static let extensions = ["txt", "pdf", "jpg", "swift", "md", "json", "png", "zip", "", "hwp"]

    /// 결정적인 가짜 이름. 일부는 NFD 한글이다.
    private static func name(_ number: Int) -> String {
        let first = words[number % words.count]
        let second = words[(number / 7) % words.count]
        let ext = extensions[(number / 3) % extensions.count]
        var name = "\(first)_\(second)-\(number)"
        if !ext.isEmpty { name += "." + ext }
        return number % 5 == 0 ? name.decomposedStringWithCanonicalMapping : name
    }

    private static func milliseconds(_ start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
    }

    @Test func searchOverSyntheticEntries() throws {
        let total = Self.fullSize ? 1_000_000 : 100_000
        let perDirectory = 1000
        let index = FileIndex()
        let root = index.addRoot(path: "/synthetic")

        let buildStart = DispatchTime.now()
        var number = 0
        var directory = 0
        while number < total {
            var listing = DirectoryListing()
            let count = min(perDirectory - 1, total - number - 1)
            for _ in 0..<count {
                listing.append(name: Self.name(number), kind: [], size: Int64(number), modified: Int64(number))
                number += 1
            }
            let folder = index.insert(name: "folder\(directory)", under: root, isDirectory: true)!
            number += 1
            directory += 1
            index.write { _ = $0.insert(listing, parent: folder) }
        }
        let buildMs = Self.milliseconds(buildStart)
        #expect(index.count == total)

        let queries: [(String, SearchQuery)] = [
            ("rare term", SearchQuery(text: "-123456")),
            ("common word", SearchQuery(text: "report")),
            ("two terms", SearchQuery(text: "notes final")),
            ("korean", SearchQuery(text: "설계")),
            ("single letter", SearchQuery(text: "e")),
            ("ext filter", SearchQuery(text: "img", extensions: ["jpg"])),
            ("by date", SearchQuery(text: "data", sort: .modificationDate(ascending: false))),
            ("no match", SearchQuery(text: "zzzzzz")),
        ]
        var lines: [String] = []
        for (label, query) in queries {
            _ = try index.search(query) // 데우기
            let started = DispatchTime.now()
            let runs = 5
            var page = SearchPage.empty
            for _ in 0..<runs { page = try index.search(query) }
            let average = Self.milliseconds(started) / Double(runs)
            lines.append(String(format: "  %-14@ %8.2f ms  (%d matches)", label as NSString, average, page.totalCount))
        }
        let memory = index.memoryUsage
        print("""
        [bench] search over \(total) synthetic entries
          insert: \(String(format: "%.0f", buildMs)) ms, memory: \(memory / 1_048_576) MB \
        (\(memory / total) bytes/entry incl. names)
        \(lines.joined(separator: "\n"))
        """)
    }

    @Test func buildFromSyntheticTreeOnDisk() throws {
        let files = Self.fullSize ? 300_000 : 5_000
        let tree = try TemporaryTree("bench")
        let perDirectory = 200
        let createStart = DispatchTime.now()
        for directory in 0..<(files / perDirectory) {
            let folder = tree.fullPath("d\(directory / 50)/sub\(directory)")
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            for file in 0..<perDirectory {
                let fd = open(folder + "/" + Self.name(directory * perDirectory + file), O_CREAT | O_WRONLY, 0o644)
                if fd >= 0 { close(fd) }
            }
        }
        let createMs = Self.milliseconds(createStart)

        let index = FileIndex()
        let report = IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])

        #expect(index.count >= files)
        #expect(report.progress.permissionDenied == 0)
        print("""
        [bench] IndexBuilder on \(index.count) on-disk entries (\(report.progress.directories) directories): \
        \(String(format: "%.0f", report.elapsed * 1000)) ms \
        (\(String(format: "%.0f", Double(index.count) / max(report.elapsed, 0.001))) entries/s); \
        creating the tree took \(String(format: "%.0f", createMs)) ms
        """)
    }
}
