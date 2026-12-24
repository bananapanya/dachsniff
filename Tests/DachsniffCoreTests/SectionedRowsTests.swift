import Testing
import Foundation
@testable import DachsniffCore

@Suite struct SectionedRowsTests {
    private let folder = URL(fileURLWithPath: "/tmp/rows", isDirectory: true)

    private func item(_ name: String, kind: String) -> FileItem {
        FileItem(url: folder.appendingPathComponent(name), name: name, isDirectory: false, kind: kind)
    }

    @Test func ungroupedHasNoHeaders() {
        let items = [item("b", kind: "텍스트"), item("a", kind: "텍스트")]
        let sections = ItemGrouper.sections(for: items, grouping: .none, sortKey: .name, ascending: true)
        let rows = SectionedRows(sections: sections)

        #expect(rows.count == 2)
        #expect(rows.items.map(\.name) == ["a", "b"])
        #expect(rows.header(at: 0) == nil)
        #expect(rows.row(of: folder.appendingPathComponent("b")) == 1)
    }

    @Test func patchesNestedSizeWithoutLosingPosition() {
        let root = FileItem(url: folder, name: "폴더", isDirectory: true)
        let child = FileItem(url: folder.appendingPathComponent("child"), name: "child", isDirectory: true)
        let sections = ItemGrouper.sections(for: [root], grouping: .none, sortKey: .name, ascending: true)
        var rows = SectionedRows(sections: sections) { $0 == root ? [child] : [] }
        let keys = rows.rowKeys
        let changed = rows.updateFolderSizes([child.with(size: 99)])
        #expect(changed == IndexSet(integer: 1))
        #expect(rows.item(at: 1)?.size == 99 && rows.items[1].size == 99)
        #expect(rows.depth(of: child.url) == 1 && rows.rowKeys == keys)
        let cleared = rows.updateFolderSizes([child])
        #expect(cleared == IndexSet(integer: 1))
        #expect(rows.item(at: 1)?.size == nil)
    }

    @Test func topLevelItemsLeaveOutExpandedChildren() {
        let root = FileItem(url: folder, name: "폴더", isDirectory: true, kind: "폴더")
        let file = item("메모.txt", kind: "문서")
        let sections = ItemGrouper.sections(for: [file, root], grouping: .kind, sortKey: .name, ascending: true)
        let rows = SectionedRows(sections: sections) { $0 == root ? [item("안쪽.txt", kind: "문서")] : [] }
        #expect(rows.items.map(\.name) == ["메모.txt", "폴더", "안쪽.txt"])
        #expect(rows.topLevelItems.map(\.name) == ["메모.txt", "폴더"])
    }

    @Test func groupedAddsHeaderRowsBeforeEachSection() {
        let items = [item("사진.png", kind: "그림"), item("메모.txt", kind: "문서"), item("표.png", kind: "그림")]
        let sections = ItemGrouper.sections(for: items, grouping: .kind, sortKey: .name, ascending: true)
        let rows = SectionedRows(sections: sections)

        #expect(rows.count == 5)
        #expect(rows.header(at: 0)?.title == "그림")
        #expect(rows.item(at: 0) == nil)
        #expect(rows.item(at: 1)?.name == "사진.png")
        #expect(rows.header(at: 3)?.title == "문서")
        #expect(rows.items.map(\.name) == ["사진.png", "표.png", "메모.txt"])
        #expect(rows.row(of: folder.appendingPathComponent("메모.txt")) == 4)
    }

    @Test func rowKeysSeparateHeadersFromItems() {
        let sections = ItemGrouper.sections(for: [item("a", kind: "텍스트")], grouping: .kind, sortKey: .name, ascending: true)
        let keys = SectionedRows(sections: sections).rowKeys

        #expect(keys.count == 2)
        #expect(keys[0].hasPrefix("\u{0}section:"))
        #expect(keys[1] == ItemListDiff.key(for: folder.appendingPathComponent("a")))
    }
}
