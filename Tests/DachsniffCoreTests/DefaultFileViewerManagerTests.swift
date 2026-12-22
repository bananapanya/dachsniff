import Testing
import Foundation
@testable import DachsniffCore

private final class FakePreferences: FileViewerPreferences {
    var fileViewer: String?
    var folder: String? = "com.apple.finder"
    var installed: Set<String> = ["com.apple.finder", "com.example.pathy", "com.bananapanya.dachsniff"]
    var failFolderChange = false
    var refuseFolderChange = false
    var folderChanges: [String] = []

    struct Failure: Error {}

    func globalFileViewer() -> String? { fileViewer }
    func setGlobalFileViewer(_ bundleID: String?) { fileViewer = bundleID }
    func folderHandler() -> String? { folder }
    func setFolderHandler(_ bundleID: String) async throws {
        if failFolderChange { throw Failure() }
        if refuseFolderChange { throw FolderHandlerChangeRefused() }
        folder = bundleID
        folderChanges.append(bundleID)
    }
    func isInstalled(bundleID: String) -> Bool { installed.contains(bundleID) }
}

@Suite struct DefaultFileViewerManagerTests {
    private let own = "com.bananapanya.dachsniff"
    private let scratch = ScratchDefaults()
    private let preferences = FakePreferences()

    private func manager() -> DefaultFileViewerManager {
        DefaultFileViewerManager(ownBundleID: own, preferences: preferences, backupDefaults: scratch.defaults)
    }

    @Test func statusReflectsPreferences() {
        #expect(manager().status() == DefaultFileViewerStatus(
            ownBundleID: own, fileViewerBundleID: nil, folderHandlerBundleID: "com.apple.finder"))
        #expect(!manager().status().isRegistered)
    }

    @Test func registerSetsBothAndRemembersPrevious() async throws {
        preferences.fileViewer = "com.example.pathy"
        preferences.folder = "com.example.pathy"
        let manager = manager()

        try await manager.register()

        #expect(manager.status().isRegistered)
        #expect(manager.backup == DefaultFileViewerBackup(
            fileViewerBundleID: "com.example.pathy", folderHandlerBundleID: "com.example.pathy"))
    }

    @Test func restoreReturnsExactPreviousValues() async throws {
        preferences.fileViewer = "com.example.pathy"
        preferences.folder = "com.example.pathy"
        let manager = manager()
        try await manager.register()

        try await manager.restore()

        #expect(preferences.fileViewer == "com.example.pathy")
        #expect(preferences.folder == "com.example.pathy")
        #expect(manager.backup == nil)
    }

    @Test func restoreDeletesFileViewerThatWasNeverSet() async throws {
        let manager = manager()
        try await manager.register()
        #expect(preferences.fileViewer == own)

        try await manager.restore()

        #expect(preferences.fileViewer == nil)
        #expect(preferences.folder == "com.apple.finder")
    }

    @Test func registeringTwiceKeepsOriginalBackup() async throws {
        preferences.fileViewer = "com.example.pathy"
        let manager = manager()
        try await manager.register()
        try await manager.register()

        try await manager.restore()

        #expect(preferences.fileViewer == "com.example.pathy")
        #expect(preferences.folder == "com.apple.finder")
    }

    @Test func partialStateKeepsBackupOfTheOtherHalf() async throws {
        preferences.fileViewer = "com.example.pathy"
        let manager = manager()
        try await manager.register()
        preferences.folder = "com.apple.finder"   // 사용자가 폴더 기본 앱만 직접 되돌림
        #expect(manager.status().isPartial)

        try await manager.register()

        #expect(manager.backup == DefaultFileViewerBackup(
            fileViewerBundleID: "com.example.pathy", folderHandlerBundleID: "com.apple.finder"))
    }

    @Test func failedFolderChangeRollsBackFileViewer() async {
        preferences.fileViewer = "com.example.pathy"
        preferences.failFolderChange = true
        let manager = manager()

        await #expect(throws: DefaultFileViewerError.self) { try await manager.register() }

        #expect(preferences.fileViewer == "com.example.pathy")
        #expect(manager.backup == nil)
    }

    @Test func refusedFolderChangeKeepsFileViewerAndCountsAsRegistered() async throws {
        preferences.fileViewer = "com.example.pathy"
        preferences.refuseFolderChange = true
        let manager = manager()

        try await manager.register()

        #expect(preferences.fileViewer == own)
        #expect(preferences.folder == "com.apple.finder")
        #expect(manager.status().folderHandlerLocked)
        #expect(manager.status().isRegistered)
        #expect(!manager.status().isPartial)
        #expect(manager.backup?.fileViewerBundleID == "com.example.pathy")
    }

    @Test func restoreAfterRefusedFolderChangeReturnsFileViewer() async throws {
        preferences.fileViewer = "com.example.pathy"
        preferences.folder = "com.example.other"
        preferences.installed.insert("com.example.other")
        preferences.refuseFolderChange = true
        let manager = manager()
        try await manager.register()

        try await manager.restore()

        #expect(preferences.fileViewer == "com.example.pathy")
        #expect(preferences.folder == "com.example.other")
        #expect(manager.backup == nil)
        #expect(!manager.status().isFileViewer)
    }

    @Test func restoreFallsBackToFinderWhenPreviousHandlerIsGone() async throws {
        preferences.folder = "com.example.pathy"
        let manager = manager()
        try await manager.register()
        preferences.installed.remove("com.example.pathy")

        try await manager.restore()

        #expect(preferences.folder == "com.apple.finder")
    }

    @Test func restoreSkipsFileViewerThatWasUninstalled() async throws {
        preferences.fileViewer = "com.example.pathy"
        let manager = manager()
        try await manager.register()
        preferences.installed.remove("com.example.pathy")

        try await manager.restore()

        #expect(preferences.fileViewer == nil)
    }

    @Test func restoreWithoutBackupGoesToFinder() async throws {
        preferences.fileViewer = own
        preferences.folder = own

        try await manager().restore()

        #expect(preferences.fileViewer == nil)
        #expect(preferences.folder == "com.apple.finder")
    }

    @Test func restoreSkipsHandlerChangeWhenAlreadyCorrect() async throws {
        let manager = manager()
        try await manager.register()
        preferences.folder = "com.apple.finder"
        preferences.folderChanges = []

        try await manager.restore()

        #expect(preferences.folderChanges.isEmpty)
    }

    @Test func failedRestoreKeepsBackupForRetry() async throws {
        preferences.folder = "com.example.pathy"
        let manager = manager()
        try await manager.register()
        preferences.failFolderChange = true

        await #expect(throws: DefaultFileViewerError.self) { try await manager.restore() }
        #expect(manager.backup != nil)

        preferences.failFolderChange = false
        try await manager.restore()
        #expect(preferences.folder == "com.example.pathy")
        #expect(manager.backup == nil)
    }
}
