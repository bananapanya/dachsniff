import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class CustomTagStoreTests {
    private let tree: SystemTempTree
    private var fileURL: URL { tree.root.appendingPathComponent("state/custom-tags.json") }

    init() throws {
        tree = try SystemTempTree()
    }

    @Test func startsEmptyWithoutFile() {
        #expect(CustomTagStore(fileURL: fileURL).tags.isEmpty)
    }

    @Test func persistsAcrossInstances() {
        let store = CustomTagStore(fileURL: fileURL)
        #expect(store.add(FinderTag(name: "업무", color: .blue)))
        #expect(store.add(FinderTag(name: "아이디어")))

        let reopened = CustomTagStore(fileURL: fileURL)

        #expect(reopened.tags == [FinderTag(name: "업무", color: .blue), FinderTag(name: "아이디어")])
        #expect(store.lastSaveError == nil)
    }

    @Test func rejectsEmptyDuplicateAndStandardNames() {
        let store = CustomTagStore(fileURL: fileURL)
        #expect(store.add(FinderTag(name: "업무")))

        #expect(!store.add(FinderTag(name: "  ")))
        #expect(!store.add(FinderTag(name: "업무")))
        #expect(!store.add(FinderTag(name: "빨간색", color: .red)))
        #expect(!store.add(FinderTag(name: "Red", color: .red)))
        #expect(!store.add(FinderTag(name: "줄\n바꿈")))
        #expect(store.tags.count == 1)
    }

    @Test func trimsNames() {
        let store = CustomTagStore(fileURL: fileURL)

        store.add(FinderTag(name: "  메모 "))

        #expect(store.tags == [FinderTag(name: "메모")])
    }

    @Test func removePersists() {
        let store = CustomTagStore(fileURL: fileURL)
        store.add(FinderTag(name: "a"))
        store.add(FinderTag(name: "b"))

        #expect(store.remove(FinderTag(name: "a")))
        #expect(!store.remove(FinderTag(name: "a")))

        #expect(CustomTagStore(fileURL: fileURL).tags == [FinderTag(name: "b")])
    }

    @Test func rememberAddsOnlyNewCustomTags() {
        let store = CustomTagStore(fileURL: fileURL)
        store.add(FinderTag(name: "기존"))

        store.remember([StandardTags.all[0], FinderTag(name: "기존"), FinderTag(name: "새것")])

        #expect(store.tags.map(\.name) == ["기존", "새것"])
    }

    @Test func corruptFileStartsEmptyAndIsOverwritten() throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: fileURL)

        let store = CustomTagStore(fileURL: fileURL)
        #expect(store.tags.isEmpty)
        store.add(FinderTag(name: "복구"))

        #expect(CustomTagStore(fileURL: fileURL).tags == [FinderTag(name: "복구")])
    }

    @Test func notifiesObservers() {
        let store = CustomTagStore(fileURL: fileURL)
        var received: [[FinderTag]] = []
        let observation = store.observe { received.append($0) }

        store.add(FinderTag(name: "알림"))
        observation.cancel()
        store.add(FinderTag(name: "무시"))

        #expect(received == [[FinderTag(name: "알림")]])
    }

    @Test func reportsSaveFailure() throws {
        // 파일 위치의 상위가 일반 파일이면 폴더를 만들 수 없다.
        let blocker = try tree.file("blocker")
        let store = CustomTagStore(fileURL: blocker.appendingPathComponent("tags.json"))

        store.add(FinderTag(name: "메모리만"))

        #expect(store.lastSaveError != nil)
        #expect(store.tags == [FinderTag(name: "메모리만")])
    }
}
