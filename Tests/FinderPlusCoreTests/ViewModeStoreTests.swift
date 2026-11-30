import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class ViewModeStoreTests {
    private let directory: URL
    private let fileURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-viewmode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("view-modes.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func folder(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: true) }

    private func make(limit: Int = 500) -> ViewModeStore { ViewModeStore(fileURL: fileURL, limit: limit) }

    private func icon(_ size: Double = 64) -> ViewSettings { ViewSettings(mode: .icon, iconSize: size) }

    @Test func unknownFolderUsesGlobalDefault() {
        let store = make()

        #expect(store.settings(for: folder("/tmp/a")) == .standard)
        #expect(!store.hasSettings(for: folder("/tmp/a")))
    }

    @Test func remembersPerFolderAndRoundTrips() {
        let store = make()
        store.setSettings(icon(100), for: folder("/tmp/a"))
        store.setSettings(ViewSettings(mode: .gallery), for: folder("/tmp/b"))

        let reloaded = make()

        #expect(reloaded.settings(for: folder("/tmp/a")) == icon(100))
        #expect(reloaded.settings(for: folder("/tmp/b")).mode == .gallery)
        #expect(reloaded.settings(for: folder("/tmp/c")) == .standard)
        #expect(reloaded.folderCount == 2)
    }

    @Test func keyIsStandardizedPath() {
        let store = make()
        store.setSettings(icon(), for: folder("/tmp/a"))

        #expect(store.hasSettings(for: URL(fileURLWithPath: "/tmp/x/../a/")))
        #expect(store.hasSettings(for: URL(fileURLWithPath: "/tmp/a")))
    }

    @Test func keyIgnoresUnicodeNormalization() {
        let store = make()
        store.setSettings(icon(), for: folder("/tmp/" + "한글".precomposedStringWithCanonicalMapping))

        #expect(store.hasSettings(for: folder("/tmp/" + "한글".decomposedStringWithCanonicalMapping)))
    }

    @Test func dropsLeastRecentlyUsedBeyondLimit() {
        let store = make(limit: 3)
        for name in ["a", "b", "c"] { store.setSettings(icon(), for: folder("/tmp/\(name)")) }
        store.markUsed(folder("/tmp/a"))
        store.setSettings(icon(), for: folder("/tmp/d"))

        #expect(store.folderCount == 3)
        #expect(!store.hasSettings(for: folder("/tmp/b")))
        #expect(store.hasSettings(for: folder("/tmp/a")))
        #expect(store.hasSettings(for: folder("/tmp/d")))
    }

    @Test func rewritingAFolderDoesNotGrowTheStore() {
        let store = make(limit: 2)
        for size in [20.0, 30, 40, 50] { store.setSettings(icon(size), for: folder("/tmp/a")) }

        #expect(store.folderCount == 1)
        #expect(store.settings(for: folder("/tmp/a")).iconSize == 50)
    }

    @Test func limitAppliesWhenReloadingWithSmallerLimit() {
        let store = make()
        for name in ["a", "b", "c", "d"] { store.setSettings(icon(), for: folder("/tmp/\(name)")) }

        let reloaded = make(limit: 2)

        #expect(reloaded.folderCount == 2)
        #expect(reloaded.hasSettings(for: folder("/tmp/d")))
        #expect(!reloaded.hasSettings(for: folder("/tmp/a")))
    }

    @Test func markUsedOrderIsPersistedWithNextChange() {
        let store = make(limit: 3)
        for name in ["a", "b", "c"] { store.setSettings(icon(), for: folder("/tmp/\(name)")) }
        store.markUsed(folder("/tmp/a"))
        store.setDefaultSettings(.standard)

        let reloaded = make(limit: 3)
        reloaded.setSettings(icon(), for: folder("/tmp/d"))

        #expect(reloaded.hasSettings(for: folder("/tmp/a")))
        #expect(!reloaded.hasSettings(for: folder("/tmp/b")))
    }

    @Test func missingFileUsesDefaults() {
        let store = make()

        #expect(store.defaultSettings == .standard)
        #expect(store.folderCount == 0)
    }

    @Test(arguments: ["not json at all", "[1,2,3]", "", "{\"folders\": 5}"])
    func corruptFileFallsBackToDefaults(contents: String) throws {
        try Data(contents.utf8).write(to: fileURL)

        let store = make()

        #expect(store.defaultSettings == .standard)
        #expect(store.folderCount == 0)

        // 이후 정상적으로 다시 쓸 수 있다.
        store.setSettings(icon(), for: folder("/tmp/a"))
        #expect(make().hasSettings(for: folder("/tmp/a")))
    }

    @Test func brokenEntryIsSkippedButOthersSurvive() throws {
        let json = #"""
        {"version":1,"defaultSettings":{"mode":"icon"},
         "folders":[{"settings":{}},{"path":"/tmp/ok","settings":{"mode":"column"}}]}
        """#
        try Data(json.utf8).write(to: fileURL)

        let store = make()

        #expect(store.defaultSettings.mode == .icon)
        #expect(store.folderCount == 1)
        #expect(store.settings(for: folder("/tmp/ok")).mode == .column)
    }

    @Test func useAsDefaultPropagatesToFoldersWithoutEntry() {
        let store = make()
        let custom = ViewSettings(mode: .column, grouping: .kind)
        store.setSettings(custom, for: folder("/tmp/a"))
        store.setSettings(icon(), for: folder("/tmp/b"))

        store.useAsDefault(from: folder("/tmp/a"))

        #expect(store.defaultSettings == custom)
        #expect(store.settings(for: folder("/tmp/never-seen")) == custom)
        #expect(store.settings(for: folder("/tmp/b")) == icon())
        #expect(make().defaultSettings == custom)
    }

    @Test func useAsDefaultFromUnknownFolderKeepsCurrentDefault() {
        let store = make()
        store.setDefaultSettings(icon(80))

        store.useAsDefault(from: folder("/tmp/none"))

        #expect(store.defaultSettings == icon(80))
    }

    @Test func resetFallsBackToCurrentDefault() {
        let store = make()
        store.setSettings(icon(), for: folder("/tmp/a"))
        store.setDefaultSettings(ViewSettings(mode: .gallery))

        store.reset(folder("/tmp/a"))

        #expect(!store.hasSettings(for: folder("/tmp/a")))
        #expect(store.settings(for: folder("/tmp/a")).mode == .gallery)
        #expect(!make().hasSettings(for: folder("/tmp/a")))
    }

    @Test func updateStartsFromDefaultAndRemembers() {
        let store = make()
        store.setDefaultSettings(ViewSettings(textSize: 14))

        store.update(for: folder("/tmp/a")) { $0.mode = .icon }

        let result = store.settings(for: folder("/tmp/a"))
        #expect(result.mode == .icon)
        #expect(result.textSize == 14)
    }

    @Test func createsMissingParentDirectory() {
        let nested = directory.appendingPathComponent("a/b/state.json")
        let store = ViewModeStore(fileURL: nested)

        store.setSettings(icon(), for: folder("/tmp/a"))

        #expect(FileManager.default.fileExists(atPath: nested.path))
    }
}
