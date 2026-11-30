import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct ColumnLayoutTests {
    // MARK: - 기본값과 불변식

    @Test func standardLayout() {
        let layout = ColumnLayout.standard

        #expect(layout.columns == [.name, .modified, .size, .kind])
        #expect(layout.sortKey == .name)
        #expect(layout.sortAscending)
        #expect(layout.width(of: .name) == ListColumn.name.defaultWidth)
    }

    @Test func toggleAddsAtEndAndRemoves() {
        var layout = ColumnLayout.standard

        layout.toggle(.created)
        #expect(layout.columns == [.name, .modified, .size, .kind, .created])
        #expect(layout.width(of: .created) == ListColumn.created.defaultWidth)

        layout.toggle(.modified)
        #expect(layout.columns == [.name, .size, .kind, .created])
        #expect(!layout.isVisible(.modified))
    }

    @Test func nameColumnCannotBeHidden() {
        var layout = ColumnLayout.standard

        layout.toggle(.name)

        #expect(layout == .standard)
    }

    @Test func hidingSortColumnFallsBackToNameAscending() {
        var layout = ColumnLayout.standard
        layout.setSort(.size, ascending: false)

        layout.toggle(.size)

        #expect(layout.sortKey == .name)
        #expect(layout.sortAscending)
    }

    @Test func sortByHiddenColumnIsIgnored() {
        var layout = ColumnLayout.standard

        layout.setSort(.created, ascending: false)

        #expect(layout.sortKey == .name)
        #expect(layout.sortAscending)
    }

    @Test func setSortKeepsKeyAndDirection() {
        var layout = ColumnLayout.standard

        layout.setSort(.kind, ascending: false)

        #expect(layout.sortKey == .kind)
        #expect(!layout.sortAscending)
    }

    // MARK: - 순서와 너비

    @Test func moveReordersOptionalColumns() {
        var layout = ColumnLayout.standard

        layout.move(.kind, to: 1)
        #expect(layout.columns == [.name, .kind, .modified, .size])

        layout.move(.kind, to: 3)
        #expect(layout.columns == [.name, .modified, .size, .kind])
    }

    @Test func moveNeverDisplacesNameColumn() {
        var layout = ColumnLayout.standard

        layout.move(.size, to: 0)
        #expect(layout.columns == [.name, .size, .modified, .kind])

        layout.move(.name, to: 2)
        #expect(layout.columns == [.name, .size, .modified, .kind])
    }

    @Test func moveClampsOutOfRangeIndex() {
        var layout = ColumnLayout.standard

        layout.move(.modified, to: 99)

        #expect(layout.columns == [.name, .size, .kind, .modified])
    }

    @Test func setWidthKeepsValueAndRepairsTooSmall() {
        var layout = ColumnLayout.standard

        layout.setWidth(250, for: .modified)
        #expect(layout.width(of: .modified) == 250)

        layout.setWidth(5, for: .modified)
        #expect(layout.width(of: .modified) == ListColumn.modified.defaultWidth)
    }

    @Test func setWidthIgnoresHiddenColumn() {
        var layout = ColumnLayout.standard

        layout.setWidth(300, for: .created)

        #expect(layout == .standard)
    }

    // MARK: - 디코딩 보정

    private func decode(_ json: String) throws -> ColumnLayout {
        try JSONDecoder().decode(ColumnLayout.self, from: Data(json.utf8))
    }

    @Test func roundTrip() throws {
        var layout = ColumnLayout.standard
        layout.toggle(.created)
        layout.move(.created, to: 1)
        layout.setWidth(200, for: .size)
        layout.setSort(.created, ascending: false)

        let data = try JSONEncoder().encode(layout)
        let decoded = try JSONDecoder().decode(ColumnLayout.self, from: data)

        #expect(decoded == layout)
    }

    @Test func decodingDropsUnknownColumns() throws {
        let layout = try decode(#"""
        {"entries":[{"column":"name","width":300},{"column":"label","width":80},{"column":"size","width":100}],
         "sortKey":"size","sortAscending":false}
        """#)

        #expect(layout.columns == [.name, .size])
        #expect(layout.width(of: .name) == 300)
        #expect(layout.sortKey == .size)
        #expect(!layout.sortAscending)
    }

    @Test func decodingRestoresMissingNameColumnAtFront() throws {
        let layout = try decode(#"{"entries":[{"column":"size","width":100},{"column":"kind","width":100}]}"#)

        #expect(layout.columns == [.name, .size, .kind])
        #expect(layout.width(of: .name) == ListColumn.name.defaultWidth)
    }

    @Test func decodingMovesMisplacedNameColumnToFront() throws {
        let layout = try decode(#"{"entries":[{"column":"size","width":100},{"column":"name","width":300}]}"#)

        #expect(layout.columns == [.name, .size])
        #expect(layout.width(of: .name) == 300)
    }

    @Test func decodingRemovesDuplicatesKeepingFirst() throws {
        let layout = try decode(#"""
        {"entries":[{"column":"name","width":300},{"column":"size","width":100},{"column":"size","width":200}]}
        """#)

        #expect(layout.columns == [.name, .size])
        #expect(layout.width(of: .size) == 100)
    }

    @Test func decodingRepairsBadWidthsAndSort() throws {
        let layout = try decode(#"""
        {"entries":[{"column":"name","width":-4},{"column":"size"}],"sortKey":"created","sortAscending":false}
        """#)

        #expect(layout.width(of: .name) == ListColumn.name.defaultWidth)
        #expect(layout.width(of: .size) == ListColumn.size.defaultWidth)
        #expect(layout.sortKey == .name)
        #expect(layout.sortAscending)
    }

    @Test func decodingToleratesGarbageEntries() throws {
        let layout = try decode(#"{"entries":[42,{"column":7},{"column":"kind","width":"wide"},null]}"#)

        #expect(layout.columns == [.name, .kind])
        #expect(layout.width(of: .kind) == ListColumn.kind.defaultWidth)
    }

    @Test func decodingEmptyOrMissingColumnsGivesStandard() throws {
        #expect(try decode(#"{"entries":[]}"#) == .standard)
        #expect(try decode("{}") == .standard)
        #expect(try decode(#"{"entries":"oops"}"#) == .standard)
    }
}

@Suite struct ColumnLayoutStoreTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "finderplus-test-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test func loadsStandardWhenNothingSaved() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(ColumnLayoutStore(defaults: defaults).load() == .standard)
    }

    @Test func saveThenLoadRestoresLayout() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        var layout = ColumnLayout.standard
        layout.toggle(.created)
        layout.setWidth(222, for: .kind)
        layout.setSort(.modified, ascending: false)

        ColumnLayoutStore(defaults: defaults).save(layout)

        #expect(ColumnLayoutStore(defaults: defaults).load() == layout)
    }

    @Test func corruptDataFallsBackToStandard() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not json".utf8), forKey: "listColumnLayout")

        #expect(ColumnLayoutStore(defaults: defaults).load() == .standard)
    }

    @Test func storesAreIsolatedByKey() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        var layout = ColumnLayout.standard
        layout.toggle(.kind)

        ColumnLayoutStore(defaults: defaults, key: "a").save(layout)

        #expect(ColumnLayoutStore(defaults: defaults, key: "b").load() == .standard)
    }
}
