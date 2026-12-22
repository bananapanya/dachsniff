import Testing
import Foundation
@testable import DachsniffCore

@Suite struct SpotlightQueryStringTests {
    @Test func emptyOrBlankTextIsNoQuery() {
        #expect(SpotlightQueryString.make(text: "", includesContent: false) == nil)
        #expect(SpotlightQueryString.make(text: "   \t ", includesContent: true) == nil)
        #expect(SpotlightQueryString.make(text: "\"\"", includesContent: false) == nil)
    }

    @Test func plainWordMatchesAnywhereInName() {
        let query = SpotlightQueryString.make(text: "report", includesContent: false)
        #expect(query == #"kMDItemFSName == "*report*"cd"#)
    }

    @Test func wordsAreAnded() {
        let query = SpotlightQueryString.make(text: "  분기  보고서 ", includesContent: false)
        #expect(query == #"kMDItemFSName == "*분기*"cd && kMDItemFSName == "*보고서*"cd"#)
    }

    @Test func contentWidensEachWordWithOr() {
        let query = SpotlightQueryString.make(text: "budget 2024", includesContent: true)
        #expect(query == """
            (kMDItemFSName == "*budget*"cd || kMDItemTextContent == "budget*"cdw) && \
            (kMDItemFSName == "*2024*"cd || kMDItemTextContent == "2024*"cdw)
            """)
    }

    @Test func quotedPhraseIsOneTerm() {
        #expect(SpotlightQueryString.terms(in: #"a "회의 자료" b"#) == ["a", "회의 자료", "b"])
        #expect(SpotlightQueryString.terms(in: #"x"y z"#) == ["x", "y z"])
        let query = SpotlightQueryString.make(text: #""q3 plan""#, includesContent: false)
        #expect(query == #"kMDItemFSName == "*q3 plan*"cd"#)
    }

    @Test func escapesQuotesAndBackslashes() {
        #expect(SpotlightQueryString.escape(#"a"b\c"#, keepingWildcards: false) == #"a\"b\\c"#)
        #expect(SpotlightQueryString.escape("a*b?c", keepingWildcards: false) == #"a\*b\?c"#)
        #expect(SpotlightQueryString.escape("a*b?c", keepingWildcards: true) == "a*b?c")

        let query = SpotlightQueryString.make(text: #"say\"hi"#, includesContent: false)
        #expect(query == #"kMDItemFSName == "*say\\*"cd && kMDItemFSName == "*hi*"cd"#)
    }

    /// 질의 문법이 깨지면 `NSPredicate`가 잡을 수 없는 예외를 내고 앱이 끝난다.
    @Test func quotesWithAccentsAndNulStayInsideTheValue() throws {
        let accent = "\u{301}"
        let text = "a\"" + accent + "b\\" + accent + " re\0port"
        let first = "a\\\"" + accent + "b\\\\" + accent
        let expected = "(kMDItemFSName == \"*\(first)*\"cd || kMDItemTextContent == \"\(first)*\"cdw)"
            + " && (kMDItemFSName == \"*report*\"cd || kMDItemTextContent == \"report*\"cdw)"

        let query = try #require(SpotlightQueryString.make(text: text, includesContent: true))
        try #require(query == expected)
        #expect(NSPredicate(fromMetadataQueryString: query) != nil)
        let nul = "\0"
        #expect(SpotlightQueryString.make(text: nul, includesContent: false) == nil)
    }

    @Test func wildcardsMatchTheWholeName() {
        #expect(SpotlightQueryString.make(text: "*.pdf", includesContent: false) == #"kMDItemFSName == "*.pdf"cd"#)
        #expect(SpotlightQueryString.make(text: "img_??.png", includesContent: false) == #"kMDItemFSName == "img_??.png"cd"#)
        let query = SpotlightQueryString.make(text: "inv*", includesContent: true)
        #expect(query == #"(kMDItemFSName == "inv*"cd || kMDItemTextContent == "inv*"cdw)"#)
    }

    @Test func wildcardOnlyTermsAreDropped() {
        #expect(SpotlightQueryString.make(text: "*", includesContent: false) == nil)
        #expect(SpotlightQueryString.make(text: "* ?? notes", includesContent: false) == #"kMDItemFSName == "*notes*"cd"#)
    }

    @Test(arguments: [
        "report", "분기 보고서", #""회의 자료" 2024"#, #"quote" and \ back"#, "*.swift", "a?c", "it's",
    ])
    func producesParsableMetadataQueries(text: String) throws {
        for includesContent in [false, true] {
            let query = try #require(SpotlightQueryString.make(text: text, includesContent: includesContent))
            #expect(NSPredicate(fromMetadataQueryString: query) != nil, "\(query)")
        }
    }
}

@Suite struct NameMatchRangesTests {
    @Test func findsEachWordIgnoringCase() {
        let ranges = NameMatchRanges.ranges(of: "rep 2024", in: "Quarterly Report 2024.pdf")
        #expect(ranges == [NSRange(location: 10, length: 3), NSRange(location: 17, length: 4)])
    }

    @Test func ignoresDiacriticsAndNormalization() {
        // 이름은 NFD(파일 시스템에서 흔한 형태), 검색어는 NFC.
        let name = "회의록.txt".decomposedStringWithCanonicalMapping
        let ranges = NameMatchRanges.ranges(of: "회의", in: name)
        #expect(ranges.count == 1)
        let matched = (name as NSString).substring(with: ranges[0])
        #expect(matched.precomposedStringWithCanonicalMapping == "회의")

        #expect(NameMatchRanges.ranges(of: "cafe", in: "Café menu") == [NSRange(location: 0, length: 4)])
    }

    @Test func mergesOverlappingRanges() {
        let ranges = NameMatchRanges.ranges(of: "abc bcd", in: "xabcdx")
        #expect(ranges == [NSRange(location: 1, length: 4)])
    }

    @Test func missingWordsAreSkipped() {
        #expect(NameMatchRanges.ranges(of: "zzz", in: "notes.md").isEmpty)
        #expect(NameMatchRanges.ranges(of: "", in: "notes.md").isEmpty)
    }
}
