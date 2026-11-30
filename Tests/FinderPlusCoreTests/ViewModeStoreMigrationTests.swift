import Testing
import Foundation
@testable import FinderPlusCore

/// 이전 버전의 전역 목록 컬럼 구성을 처음 한 번만 기본 설정으로 옮겨 오는지.
@Suite final class ViewModeStoreMigrationTests {
    private let directory: URL
    private let fileURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-viewmode-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("view-settings.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private var oldLayout: ColumnLayout {
        ColumnLayout(entries: [.init(.name, width: 300), .init(.size), .init(.kind)], sortKey: .size, sortAscending: false)
    }

    private func migrated(_ layout: ColumnLayout) -> ViewSettings {
        var settings = ViewSettings()
        settings.listColumns = layout
        settings.setSort(layout.sortKey, ascending: layout.sortAscending)
        return settings
    }

    @Test func firstRunAdoptsOldLayoutAsDefault() {
        let store = ViewModeStore(fileURL: fileURL)

        #expect(!store.loadedSavedFile)
        #expect(store.adoptInitialDefault { self.migrated(self.oldLayout) })
        #expect(store.defaultSettings.listColumns == oldLayout)
        #expect(store.defaultSettings.sortKey == .size)
        #expect(!store.defaultSettings.sortAscending)
        #expect(ViewModeStore(fileURL: fileURL).defaultSettings.listColumns == oldLayout)
    }

    @Test func laterRunsKeepTheSavedDefault() {
        let first = ViewModeStore(fileURL: fileURL)
        first.setDefaultSettings(ViewSettings(mode: .icon))

        let second = ViewModeStore(fileURL: fileURL)
        var asked = false
        let adopted = second.adoptInitialDefault {
            asked = true
            return self.migrated(self.oldLayout)
        }

        #expect(second.loadedSavedFile)
        #expect(!adopted)
        #expect(!asked)
        #expect(second.defaultSettings.mode == .icon)
    }

    @Test func nothingToMigrateLeavesStandard() {
        let store = ViewModeStore(fileURL: fileURL)

        #expect(!store.adoptInitialDefault { nil })
        #expect(store.defaultSettings == .standard)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }
}
