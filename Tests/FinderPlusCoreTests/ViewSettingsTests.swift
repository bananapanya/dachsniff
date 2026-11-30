import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct ViewSettingsTests {
    @Test func defaultsMatchFinder() {
        let settings = ViewSettings.standard

        #expect(settings.mode == .list)
        #expect(settings.listColumns == .standard)
        #expect(settings.sortKey == .name)
        #expect(settings.sortAscending)
        #expect(settings.grouping == .none)
        #expect(settings.iconSize == 64)
        #expect(settings.textSize == 12)
        #expect(!settings.showsPreview)
    }

    @Test func titlesAreKorean() {
        #expect(ViewMode.allCases.map(\.title) == ["목록", "아이콘", "컬럼", "갤러리"])
        #expect(Grouping.allCases.map(\.title) == ["없음", "종류", "수정일", "생성일", "크기"])
    }

    @Test func sizesAreClamped() {
        var settings = ViewSettings(iconSize: 9999, textSize: 3)
        #expect(settings.iconSize == 512)
        #expect(settings.textSize == 10)

        settings.iconSize = 1
        settings.textSize = 99
        #expect(settings.iconSize == 16)
        #expect(settings.textSize == 16)

        settings.iconSize = .nan
        #expect(settings.iconSize == ViewSettings.defaultIconSize)
    }

    @Test func roundTripsThroughJSON() throws {
        var layout = ColumnLayout.standard
        layout.toggle(.created)
        layout.setWidth(250, for: .name)
        var settings = ViewSettings(mode: .gallery, listColumns: layout, grouping: .modified,
                                    iconSize: 128, textSize: 14, showsPreview: true)
        settings.setSort(.created, ascending: false)

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(ViewSettings.self, from: data)

        #expect(decoded == settings)
    }

    @Test func decodingFallsBackPerField() throws {
        let json = #"{"mode":"hologram","grouping":"size","iconSize":"huge","textSize":14}"#

        let decoded = try JSONDecoder().decode(ViewSettings.self, from: Data(json.utf8))

        #expect(decoded.mode == .list)
        #expect(decoded.grouping == .size)
        #expect(decoded.iconSize == ViewSettings.defaultIconSize)
        #expect(decoded.textSize == 14)
        #expect(decoded.listColumns == .standard)
    }

    @Test func emptyObjectDecodesToDefaults() throws {
        let decoded = try JSONDecoder().decode(ViewSettings.self, from: Data("{}".utf8))

        #expect(decoded == .standard)
    }

    @Test func setSortKeepsVisibleColumnIndicatorInSync() {
        var settings = ViewSettings.standard

        settings.setSort(.size, ascending: false)
        #expect(settings.sortKey == .size)
        #expect(settings.listColumns.sortKey == .size)
        #expect(!settings.listColumns.sortAscending)

        // 보이지 않는 컬럼(생성일)으로도 정렬할 수 있다. 목록 헤더 표시는 그대로.
        settings.setSort(.created, ascending: true)
        #expect(settings.sortKey == .created)
        #expect(settings.listColumns.sortKey == .size)
    }
}
