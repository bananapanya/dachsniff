import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct TagSelectionTests {
    private let red = StandardTags.tag(for: .red)!
    private let blue = StandardTags.tag(for: .blue)!
    private let work = FinderTag(name: "Work")
    private let englishRed = FinderTag(name: "Red", color: .red)

    // MARK: - 선택 상태

    @Test func stateIsAllMixedOrNone() {
        let selection = TagSelection([[red, work], [englishRed], [red, blue]])

        #expect(selection.state(of: red) == .all)
        #expect(selection.state(of: blue) == .mixed)
        #expect(selection.state(of: work) == .mixed)
        #expect(selection.state(of: FinderTag(name: "없음")) == .none)
    }

    @Test func emptySelectionHasNoTags() {
        let selection = TagSelection([])

        #expect(selection.isEmpty)
        #expect(selection.state(of: red) == .none)
        #expect(selection.commonTags.isEmpty)
        #expect(selection.allTags.isEmpty)
    }

    @Test func toggleAddsUnlessEveryItemHasIt() {
        #expect(TagSelectionState.none.togglingAdds)
        #expect(TagSelectionState.mixed.togglingAdds)
        #expect(!TagSelectionState.all.togglingAdds)
    }

    @Test func commonAndAllTagsKeepFirstOrder() {
        let selection = TagSelection([[work, red, blue], [blue, red], [red, blue, work]])

        #expect(selection.commonTags == [red, blue])
        #expect(selection.allTags == [work, red, blue])
    }

    @Test func allTagsMergesStandardTagsStoredInOtherLanguages() {
        let selection = TagSelection([[englishRed], [red]])

        #expect(selection.allTags == [englishRed])
        #expect(selection.commonTags == [englishRed])
    }

    // MARK: - 목록과 이름

    @Test func availableListsStandardThenCustomThenSelection() {
        let custom = [work, FinderTag(name: "개인", color: .green)]
        let list = TagCatalog.available(custom: custom, inSelection: [englishRed, FinderTag(name: "임시")])

        #expect(list.prefix(7).map(\.name) == StandardTags.all.map(\.name))
        #expect(list.dropFirst(7).map(\.name) == ["Work", "개인", "임시"])
    }

    @Test func resolveFindsKnownTagsIgnoringCaseAndTrims() {
        let known = TagCatalog.available(custom: [work])

        #expect(TagCatalog.resolve("  빨간색 ", known: known) == red)
        #expect(TagCatalog.resolve("work", known: known) == work)
        #expect(TagCatalog.resolve("새 태그", known: known) == FinderTag(name: "새 태그"))
        #expect(TagCatalog.resolve("   ", known: known) == nil)
        #expect(TagCatalog.resolve("두\n줄", known: known) == nil)
    }

    @Test func completionsMatchPrefixAndSkipAttachedTags() {
        let known = [red, work, FinderTag(name: "Workshop"), FinderTag(name: "노트")]

        #expect(TagCatalog.completions(for: "wo", known: known) == ["Work", "Workshop"])
        #expect(TagCatalog.completions(for: "wo", known: known, excluding: [work]) == ["Workshop"])
        #expect(TagCatalog.completions(for: "", known: known, excluding: [red]).count == 3)
        #expect(TagCatalog.completions(for: "shop", known: known).isEmpty)
    }

    @Test func differenceReportsAddedAndRemoved() {
        let change = TagCatalog.difference(from: [red, work], to: [englishRed, blue, blue])

        #expect(change.added == [blue])
        #expect(change.removed == [work])
    }

    // MARK: - 행의 점

    @Test func dotColorsKeepLatestThreeDistinctColorsInOrder() {
        let tags = [red, FinderTag(name: "Work"), blue, FinderTag(name: "A", color: .green),
                    FinderTag(name: "B", color: .blue), FinderTag(name: "C", color: .yellow)]

        #expect(TagCatalog.dotColors(for: tags) == [.green, .blue, .yellow])
        #expect(TagCatalog.dotColors(for: [work]).isEmpty)
        #expect(TagCatalog.dotColors(for: [red, blue], limit: 1) == [.blue])
    }
}
