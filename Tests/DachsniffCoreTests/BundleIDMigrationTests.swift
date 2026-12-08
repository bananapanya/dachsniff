import Testing
import Foundation
@testable import DachsniffCore

@Suite final class BundleIDMigrationTests {
    private final class FakeViewer: FileViewerPreferences {
        var current: String?
        func globalFileViewer() -> String? { current }
        func setGlobalFileViewer(_ bundleID: String?) { current = bundleID }
        func folderHandler() -> String? { nil }
        func setFolderHandler(_ bundleID: String) async throws {}
        func isInstalled(bundleID: String) -> Bool { true }
    }

    private let old = ScratchDefaults()
    private let new = ScratchDefaults()
    private let viewer = FakeViewer()

    private func migrate() {
        BundleIDMigration(defaults: new.defaults, domain: new.suite, legacyDomain: old.suite, viewer: viewer).runIfNeeded()
    }

    @Test func carriesSettingsButNotTheSetupFlag() {
        old.defaults.set("com.googlecode.iterm2", forKey: "terminalBundleID")
        old.defaults.set(true, forKey: "showHiddenFiles")
        old.defaults.set(true, forKey: "SetupAssistantShown")
        migrate()
        #expect(new.defaults.string(forKey: "terminalBundleID") == "com.googlecode.iterm2")
        #expect(new.defaults.bool(forKey: "showHiddenFiles"))
        #expect(new.defaults.object(forKey: "SetupAssistantShown") == nil)
    }

    @Test func keepsNewValues() {
        old.defaults.set("old", forKey: "key")
        new.defaults.set("new", forKey: "key")
        migrate()
        #expect(new.defaults.string(forKey: "key") == "new")
    }

    @Test func runsOnce() {
        migrate()
        old.defaults.set("late", forKey: "key")
        viewer.current = old.suite
        migrate()
        #expect(new.defaults.object(forKey: "key") == nil)
        #expect(viewer.current == old.suite)
    }

    @Test func movesFileViewerOnlyFromTheOldID() {
        viewer.current = old.suite
        migrate()
        #expect(viewer.current == new.suite)
    }

    @Test func leavesOtherFileViewers() {
        viewer.current = "com.example.pathy"
        migrate()
        #expect(viewer.current == "com.example.pathy")
    }
}
