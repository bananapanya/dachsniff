import Testing
import Foundation
@testable import FinderPlusCore

/// 전용 UserDefaults suite를 만들고 끝나면 지운다.
final class ScratchDefaults {
    let suite = "finderplus-test-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suite)!
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
    }
}

@Suite struct HotKeySettingsStoreTests {
    private let scratch = ScratchDefaults()
    private let optionSpace = KeyCombination(keyCode: 49, modifiers: .option)
    private let ctrlCmdF = KeyCombination(keyCode: 3, modifiers: [.control, .command])

    @Test func startsEmptyAndPersistsAssignments() {
        let store = HotKeySettingsStore(defaults: scratch.defaults)
        #expect(store.combination(for: .quickSearch) == nil)

        #expect(store.assign(optionSpace, to: .quickSearch) == .saved)

        let reloaded = HotKeySettingsStore(defaults: scratch.defaults)
        #expect(reloaded.combination(for: .quickSearch) == optionSpace)
        #expect(reloaded.combination(for: .bringToFront) == nil)
    }

    @Test func rejectsCombinationUsedByAnotherAction() {
        let store = HotKeySettingsStore(defaults: scratch.defaults)
        store.assign(optionSpace, to: .quickSearch)

        #expect(store.assign(optionSpace, to: .bringToFront) == .conflict(.quickSearch))
        #expect(store.combination(for: .bringToFront) == nil)
        // 자기 자신에게 다시 주는 것은 충돌이 아니다.
        #expect(store.assign(optionSpace, to: .quickSearch) == .saved)
    }

    @Test func rejectsInvalidCombination() {
        let store = HotKeySettingsStore(defaults: scratch.defaults)
        #expect(store.assign(KeyCombination(keyCode: 3, modifiers: .shift), to: .quickSearch) == .invalid)
        #expect(store.combination(for: .quickSearch) == nil)
    }

    @Test func assigningNilTurnsActionOff() {
        let store = HotKeySettingsStore(defaults: scratch.defaults)
        store.assign(ctrlCmdF, to: .bringToFront)
        #expect(store.assign(nil, to: .bringToFront) == .saved)
        #expect(store.combination(for: .bringToFront) == nil)
    }

    @Test func corruptedValueReadsAsOff() {
        scratch.defaults.set(Data("not json".utf8), forKey: "hotKey.quickSearch")
        #expect(HotKeySettingsStore(defaults: scratch.defaults).combination(for: .quickSearch) == nil)
    }
}

@Suite struct SearchSettingsStoreTests {
    private let scratch = ScratchDefaults()

    private func folder(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: true) }

    @Test func addsRemovesAndPersists() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        #expect(store.addExcludedFolder(folder("/Users/me/node_modules")))
        #expect(store.addExcludedFolder(folder("/Library/Caches")))

        let reloaded = SearchSettingsStore(defaults: scratch.defaults)
        #expect(reloaded.excludedFolders.map(\.path) == ["/Library/Caches", "/Users/me/node_modules"])

        reloaded.removeExcludedFolder(folder("/Library/Caches"))
        #expect(SearchSettingsStore(defaults: scratch.defaults).excludedFolders.map(\.path) == ["/Users/me/node_modules"])
    }

    @Test func normalizesAndIgnoresDuplicates() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        #expect(store.addExcludedFolder(folder("/a/b/")))
        #expect(!store.addExcludedFolder(folder("/a/x/../b")))
        #expect(store.excludedFolders.count == 1)
    }

    @Test func childOfExcludedFolderIsNotAddedAndParentAbsorbsChildren() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        store.addExcludedFolder(folder("/a/b/c"))
        #expect(!store.addExcludedFolder(folder("/a/b/c/d")))

        store.addExcludedFolder(folder("/a/b"))
        #expect(store.excludedFolders.map(\.path) == ["/a/b"])
    }

    @Test func exclusionRespectsFolderBoundary() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        store.addExcludedFolder(folder("/a/b"))

        #expect(store.isExcluded(folder("/a/b")))
        #expect(store.isExcluded(URL(fileURLWithPath: "/a/b/c/file.txt")))
        #expect(!store.isExcluded(folder("/a/bc")))
        #expect(!store.isExcluded(folder("/a")))
    }

    @Test func rootExcludesEverything() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        store.addExcludedFolder(folder("/"))
        #expect(store.isExcluded(URL(fileURLWithPath: "/anything/at/all")))
    }
}
