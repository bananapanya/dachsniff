import Testing
import Foundation
@testable import DachsniffCore

@Suite struct FileIndexSearchTests {
    // MARK: - 일치 규칙

    @Test func matchesCaseInsensitiveSubstring() throws {
        let index = makeIndex(["Docs/ReadMe.MD", "src/main.swift", "readme-old.txt"])

        #expect(Set(try index.paths("README")) == ["/r/Docs/ReadMe.MD", "/r/readme-old.txt"])
        #expect(try index.paths("AIN.SW") == ["/r/src/main.swift"])
    }

    @Test func koreanQueryMatchesDecomposedNamesAndViceVersa() throws {
        let nfd = "한글문서.hwp".decomposedStringWithCanonicalMapping
        let nfc = "보고서 한글.txt".precomposedStringWithCanonicalMapping
        let index = makeIndex([nfd, nfc, "english.txt"])

        #expect(Set(try index.paths("한글")) == ["/r/" + nfd, "/r/" + nfc])
        #expect(Set(try index.paths("한글".decomposedStringWithCanonicalMapping)) == ["/r/" + nfd, "/r/" + nfc])
        #expect(try index.paths("문서") == ["/r/" + nfd])
    }

    @Test func ignoresDiacriticsAndWidth() throws {
        let index = makeIndex(["Café Menu.pdf", "ＦＵＬＬ.txt", "resume.doc", "Résumé.doc"])

        #expect(try index.paths("cafe") == ["/r/Café Menu.pdf"])
        #expect(try index.paths("full") == ["/r/ＦＵＬＬ.txt"])
        #expect(Set(try index.paths("résumé")) == ["/r/resume.doc", "/r/Résumé.doc"])
    }

    @Test func allTermsMustMatchInAnyOrder() throws {
        let index = makeIndex(["2024 report final.pdf", "report draft.pdf", "final 2023.pdf"])

        #expect(try index.paths("final report") == ["/r/2024 report final.pdf"])
        #expect(try index.paths("  report   2024 ") == ["/r/2024 report final.pdf"])
    }

    @Test func characterMaskNeverHidesARealMatch() throws {
        // 숫자·문장부호·한글은 마스크 비트를 나눠 쓰므로 바이트 비교까지 가야 한다.
        let index = makeIndex(["v1.2-final_b.txt", "x9.y", "가나다.md", "qq"])

        #expect(try index.paths("1.2-f") == ["/r/v1.2-final_b.txt"])
        #expect(try index.paths("9.") == ["/r/x9.y"])
        #expect(try index.paths("_b") == ["/r/v1.2-final_b.txt"])
        #expect(try index.paths("나다") == ["/r/가나다.md"])
        #expect(try index.paths("q") == ["/r/qq"])
        #expect(try index.paths("21").isEmpty)
        #expect(try index.paths("다나").isEmpty)
    }

    @Test func emptyQueryMatchesEverythingButRoots() throws {
        let index = makeIndex(["a/b"])

        #expect(try index.search(SearchQuery(text: "")).totalCount == 2)
    }

    // MARK: - 조건

    @Test func filtersByKind() throws {
        let index = makeIndex(["photos/", "photos.zip", "old photos/"])

        #expect(Set(try index.paths("photos") { $0.kind = .foldersOnly }) == ["/r/photos", "/r/old photos"])
        #expect(try index.paths("photos") { $0.kind = .filesOnly } == ["/r/photos.zip"])
    }

    @Test func filtersByExtensionWithOrWithoutDot() throws {
        let index = makeIndex(["a.PDF", "b.pdf.zip", "c.txt", "pdf/"])

        #expect(Set(try index.paths("") { $0.extensions = ["pdf", ".TXT"] }) == ["/r/a.PDF", "/r/c.txt"])
    }

    @Test func filtersByPathPrefix() throws {
        let index = makeIndex(["work/notes.txt", "work/sub/notes.md", "home/notes.txt", "workshop/notes.txt"])

        #expect(Set(try index.paths("notes") { $0.underPath = "/r/work" })
            == ["/r/work/notes.txt", "/r/work/sub/notes.md"])
        #expect(try index.paths("notes") { $0.underPath = "/r/missing" }.isEmpty)
    }

    @Test func excludesHiddenItemsAndHiddenSubtreesWhenAsked() throws {
        let index = makeIndex([".git/config", "config.yml", ".config"])

        #expect(try index.paths("config") { $0.includeHidden = false } == ["/r/config.yml"])
        #expect(try index.paths("config").count == 3)
    }

    // MARK: - 순위와 페이지

    @Test func ranksExactThenPrefixThenSubstringThenShallower() throws {
        let index = makeIndex(["deep/er/notes", "my notes.txt", "notes-2024.txt", "a/notes.txt", "notes"])

        let page = try index.search(SearchQuery(text: "notes"))

        #expect(page.hits.map(\.path) == [
            "/r/notes", "/r/a/notes.txt", "/r/deep/er/notes", "/r/notes-2024.txt", "/r/my notes.txt",
        ])
        #expect(page.hits.map(\.match) == [.exact, .exact, .exact, .prefix, .substring])
    }

    @Test func sortsByDateAndSize() throws {
        let index = makeIndex([])
        let root = try #require(index.lookup(path: "/r"))
        for (name, size, time) in [("a.log", 30, 100.0), ("b.log", 10, 300.0), ("c.log", 20, 200.0)] {
            index.insert(
                name: name, under: root, isDirectory: false, size: Int64(size),
                modificationDate: Date(timeIntervalSince1970: time)
            )
        }

        #expect(try index.paths("log") { $0.sort = .modificationDate(ascending: false) }
            == ["/r/b.log", "/r/c.log", "/r/a.log"])
        #expect(try index.paths("log") { $0.sort = .size(ascending: true) } == ["/r/b.log", "/r/c.log", "/r/a.log"])
        #expect(try index.paths("log") { $0.sort = .name(ascending: false) } == ["/r/c.log", "/r/b.log", "/r/a.log"])
    }

    /// 한글은 글자마다 3바이트라 앞 몇 글자만 같아도 정렬 키에 든 부분이 같아진다.
    @Test func sortsNamesThatDifferOnlyAfterALongPrefix() throws {
        let index = makeIndex(["2024년 회의록 3월.txt", "2024년 회의록 1월.txt", "2024년 회의록", "2024년 회의록 2월.txt"])
        let sorted = ["2024년 회의록", "2024년 회의록 1월.txt", "2024년 회의록 2월.txt", "2024년 회의록 3월.txt"].map { "/r/" + $0 }

        #expect(try index.paths("회의록") { $0.sort = .name(ascending: true) } == sorted)
        #expect(try index.paths("회의록") { $0.sort = .name(ascending: false) } == sorted.reversed())
        #expect(try index.paths("회의록") { $0.sort = .name(ascending: true); $0.limit = 2 } == Array(sorted.prefix(2)))
    }

    @Test func pagesAreStableAndReportTotal() throws {
        let names = (0..<250).map { String(format: "item-%03d.txt", $0) }
        let index = makeIndex(names)
        var seen: [String] = []

        for page in 0..<3 {
            let result = try index.search(SearchQuery(text: "item", sort: .name(ascending: true), offset: page * 100))
            #expect(result.totalCount == 250)
            seen += result.hits.map(\.name)
        }

        #expect(seen == names)
    }

    @Test func spansManyChunksAcrossThreads() throws {
        let index = makeIndex([])
        let root = try #require(index.lookup(path: "/r"))
        for number in 0..<(IndexSearcher.chunkSize * 3 + 7) {
            index.insert(name: "f\(number)\(number % 1000 == 0 ? "needle" : "")", under: root, isDirectory: false)
        }

        let page = try index.search(SearchQuery(text: "NEEDLE", limit: 5))

        #expect(page.totalCount == 99)
        #expect(page.hits.count == 5)
    }

    /// 조각마다 추린 상위 항목을 합친 결과는, 모두 정렬해 잘라 낸 것과 순서까지 같아야 한다.
    @Test func largePagesKeepTheFullOrderAcrossChunks() throws {
        let index = makeIndex([])
        let root = try #require(index.lookup(path: "/r"))
        let count = IndexSearcher.chunkSize * 3 + 11
        for number in 0..<count {
            index.insert(name: "f\(number &* 7919 % count)", under: root, isDirectory: false, size: Int64(number % 97))
        }
        for sort in [SearchQuery.Sort.relevance, .name(ascending: true), .name(ascending: false), .size(ascending: false)] {
            let all = try index.search(SearchQuery(text: "f", sort: sort, limit: count)).hits.map(\.id)
            #expect(all.count == count)
            for (offset, limit) in [(0, 5000), (0, 40_000), (20_000, 200), (count - 3, 10)] {
                let page = try index.search(SearchQuery(text: "f", sort: sort, offset: offset, limit: limit))
                #expect(page.totalCount == count)
                #expect(page.hits.map(\.id) == Array(all.dropFirst(offset).prefix(limit)))
            }
        }
    }

    // MARK: - 취소

    @Test func cancelledSearchThrows() throws {
        let index = makeIndex(["a"])
        let cancellation = SearchCancellation()
        cancellation.cancel()

        #expect(throws: SearchError.cancelled) { try index.search(SearchQuery(text: "a"), cancellation: cancellation) }
    }

    @Test func cancellingDuringScanStopsIt() async throws {
        let index = makeIndex([])
        let root = try #require(index.lookup(path: "/r"))
        for number in 0..<400_000 { index.insert(name: "name\(number)", under: root, isDirectory: false) }
        let cancellation = SearchCancellation()

        let task = Task.detached { try index.search(SearchQuery(text: "zzz"), cancellation: cancellation) }
        cancellation.cancel()

        await #expect(throws: SearchError.cancelled) { try await task.value }
    }
}
