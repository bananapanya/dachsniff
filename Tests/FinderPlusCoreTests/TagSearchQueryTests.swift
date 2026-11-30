import Testing
import Foundation
@testable import FinderPlusCore

@Suite("태그로 찾기")
struct TagSearchQueryTests {
    @Test func standardColorTagMatchesLocalizedAndEnglishNames() {
        let red = StandardTags.tag(for: .red)!
        #expect(red.searchNames == ["빨간색", "Red"])
        #expect(SpotlightQueryString.tagQuery(for: red) == #"(kMDItemUserTags == "빨간색"c || kMDItemUserTags == "Red"c)"#)
        // 영어로 붙은 표준 태그도 같은 이름들로 찾는다.
        #expect(FinderTag(name: "Red", color: .red).searchNames == ["빨간색", "Red"])
    }

    @Test func customTagMatchesOnlyItsNameEscaped() {
        let tag = FinderTag(name: #"작업 "A""#, color: .blue)
        #expect(tag.searchNames == [#"작업 "A""#])
        #expect(SpotlightQueryString.tagQuery(for: tag) == #"kMDItemUserTags == "작업 \"A\""c"#)
        #expect(SpotlightQueryString.tagQuery(for: FinderTag(name: "a*b")) == #"kMDItemUserTags == "a\*b"c"#)
    }

    @Test func tagRequestIsNotEmptyAndSkipsIndex() {
        let tag = FinderTag(name: "프로젝트")
        let request = PaneSearchRequest(text: "", scope: .thisMac, includesContent: false, tag: tag)
        #expect(!request.isEmpty)
        #expect(!request.usesIndex)
        #expect(request.spotlightQuery == #"kMDItemUserTags == "프로젝트"c"#)

        let inFolder = PaneSearchRequest(text: "보고", scope: .folder(URL(fileURLWithPath: "/tmp")), includesContent: false, tag: tag)
        #expect(!inFolder.usesIndex)
        #expect(inFolder.spotlightQuery == #"kMDItemUserTags == "프로젝트"c && kMDItemFSName == "*보고*"cd"#)
    }

    @Test func plainRequestQueryIsUnchanged() {
        let request = PaneSearchRequest(text: "보고", scope: .thisMac, includesContent: false)
        #expect(request.spotlightQuery == SpotlightQueryString.make(text: "보고", includesContent: false))
        #expect(PaneSearchRequest(text: " ", scope: .thisMac, includesContent: false).isEmpty)
    }
}
