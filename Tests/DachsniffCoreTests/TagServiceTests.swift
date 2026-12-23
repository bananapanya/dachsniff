import Testing
import Foundation
@testable import DachsniffCore

@Suite final class TagServiceTests {
    private let tree: SystemTempTree
    private let service = TagService()
    private let red = StandardTags.tag(for: .red)!
    private let blue = StandardTags.tag(for: .blue)!

    init() throws {
        tree = try SystemTempTree()
    }

    // MARK: - 값 타입

    @Test func standardTagsAreInFinderOrderWithLabelNumbers() {
        let pairs = StandardTags.all.map { ($0.name, $0.color.labelNumber) }

        #expect(pairs.map(\.0) == ["빨간색", "주황색", "노란색", "초록색", "파란색", "보라색", "회색"])
        #expect(pairs.map(\.1) == [6, 7, 5, 2, 4, 3, 1])
    }

    @Test func colorLabelNumbersRoundTrip() {
        for color in TagColor.allCases {
            #expect(TagColor(labelNumber: color.labelNumber) == color)
        }
        #expect(TagColor(labelNumber: 99) == nil)
        #expect(TagColor.none.standardName == nil)
    }

    @Test func storageStringParsing() {
        #expect(FinderTag(storageString: "Work") == FinderTag(name: "Work"))
        #expect(FinderTag(storageString: "Work\n0") == FinderTag(name: "Work"))
        #expect(FinderTag(storageString: "Red\n6") == FinderTag(name: "Red", color: .red))
        #expect(FinderTag(storageString: "Odd\nx") == FinderTag(name: "Odd"))
        #expect(FinderTag(name: "이름", color: .green).storageString == "이름\n2")
        #expect(FinderTag(name: "이름").storageString == "이름")
    }

    @Test func standardTagsMatchAcrossLanguages() {
        let english = FinderTag(name: "Red", color: .red)

        #expect(english.isSameTag(as: red))
        #expect(!english.isSameTag(as: blue))
        #expect(!FinderTag(name: "Red").isSameTag(as: FinderTag(name: "빨간색")))
        #expect(FinderTag(name: "업무", color: .red).isSameTag(as: FinderTag(name: "업무", color: .blue)))
    }

    // MARK: - 디스크

    @Test func writeThenReadKeepsOrderNamesAndColors() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        let tags = [red, FinderTag(name: "업무"), FinderTag(name: "개인", color: .purple)]

        try service.setTags(tags, of: url)

        #expect(service.tags(of: url) == tags)
        // 시스템이 보는 이름 목록에도 반영된다(색은 이름에 포함되지 않는다).
        let names = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]).tagNames
        #expect(names == ["빨간색", "업무", "개인"])
    }

    @Test func readsTagsWrittenByTheSystem() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        // `URLResourceValues.tagNames`의 setter는 macOS 26부터라 NSURL로 쓴다.
        try (url as NSURL).setResourceValue(["Project"], forKey: .tagNamesKey)

        #expect(service.tags(of: url) == [FinderTag(name: "Project")])
    }

    @Test func emptyListRemovesTags() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        try service.setTags([red], of: url)

        try service.setTags([], of: url)

        #expect(service.tags(of: url).isEmpty)
        #expect(ExtendedAttributes.read(ExtendedAttributes.userTags, at: url) == nil)
    }

    @Test func untaggedAndMissingItemsHaveNoTags() throws {
        let url = try tree.file("a.txt")

        #expect(service.tags(of: url).isEmpty)
        #expect(service.tags(of: tree.root.appendingPathComponent("none")).isEmpty)
    }

    @Test func addTagIsIdempotentAndUpdatesColorInPlace() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        try service.addTag(FinderTag(name: "업무"), to: url)
        try service.addTag(blue, to: url)

        try service.addTag(FinderTag(name: "업무", color: .orange), to: url)
        try service.addTag(blue, to: url)

        #expect(service.tags(of: url) == [FinderTag(name: "업무", color: .orange), blue])
    }

    @Test func removeTagLeavesOthers() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        try service.setTags([red, blue], of: url)

        try service.removeTag(FinderTag(name: "Red", color: .red), from: url)

        #expect(service.tags(of: url) == [blue])
    }

    @Test func addingToUnreadableTagsKeepsThem() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let hidden = try tree.file("쓰기 전용.txt"), odd = try tree.file("모르는 형식.txt")
        try service.setTags([red, FinderTag(name: "업무")], of: hidden)
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: hidden.path)
        try ExtendedAttributes.writePropertyList(["업무", 5] as [Any], name: ExtendedAttributes.userTags, at: odd)
        let stored = ExtendedAttributes.read(ExtendedAttributes.userTags, at: odd)

        let result = service.addTag(blue, to: [hidden, odd])

        #expect(result.succeeded.isEmpty && result.failed.count == 2)
        #expect(result.failed.first?.error.reason == .permissionDenied)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: hidden.path)
        #expect(service.tags(of: hidden) == [red, FinderTag(name: "업무")])
        #expect(ExtendedAttributes.read(ExtendedAttributes.userTags, at: odd) == stored)
    }

    /// Finder와 다른 앱은 태그를 지운 뒤에도 남은 색 레이블을 그 색의 태그로 보여 준다.
    @Test func colorLabelFollowsTheLastColoredTag() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        func label() throws -> Int? {
            try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.labelNumberKey]).labelNumber
        }
        try (url as NSURL).setResourceValue(["빨간색", "파란색"], forKey: .tagNamesKey)
        #expect(try label() == TagColor.blue.labelNumber)

        try service.removeTag(blue, from: url)
        #expect(try label() == TagColor.red.labelNumber)
        try service.setTags([red, FinderTag(name: "업무", color: .green), FinderTag(name: "개인")], of: url)
        #expect(try label() == TagColor.green.labelNumber)
        try service.setTags([], of: url)
        #expect(try label() == 0)
        #expect(try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]).tagNames?.isEmpty != false)
    }

    @Test func labelWithoutTagsReadsAsItsColorAndCanBeRemoved() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")
        try (url as NSURL).setResourceValue(TagColor.purple.labelNumber, forKey: .labelNumberKey)
        #expect(service.tags(of: url) == [StandardTags.tag(for: .purple)!])

        try service.removeTag(StandardTags.tag(for: .purple)!, from: url)

        #expect(service.tags(of: url).isEmpty)
    }

    @Test func batchAddRemoveAndMixedState() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let urls = [try tree.file("a.txt"), try tree.file("b.txt"), try tree.file("c.txt")]
        try service.addTag(blue, to: urls[0])

        #expect(service.hasTag(blue, in: urls) == nil)
        #expect(service.hasTag(red, in: urls) == false)

        let added = service.addTag(blue, to: urls)
        #expect(added.isComplete && added.succeeded == urls)
        #expect(service.hasTag(blue, in: urls) == true)

        let removed = service.removeTag(blue, from: urls)
        #expect(removed.isComplete)
        #expect(service.hasTag(blue, in: urls) == false)
        #expect(service.hasTag(blue, in: []) == false)
    }

    @Test func batchReportsPerItemFailures() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let good = try tree.file("good.txt")
        let missing = tree.root.appendingPathComponent("missing.txt")

        let result = service.addTag(red, to: [good, missing])

        #expect(result.succeeded == [good])
        #expect(result.failed.count == 1)
        #expect(result.failed.first?.url == missing)
        #expect(result.failed.first?.error.reason == .notFound)
        #expect(result.failed.first?.error.action == "태그를 변경하지")
    }

    @Test func duplicatesAreCollapsedOnWrite() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")

        try service.setTags([red, FinderTag(name: "Red", color: .red), FinderTag(name: "")], of: url)

        #expect(service.tags(of: url) == [red])
    }
}
