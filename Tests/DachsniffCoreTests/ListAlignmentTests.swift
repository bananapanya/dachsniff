import Testing
import Foundation
@testable import DachsniffCore

/// 큰 목록을 나란히 훑어 비교한 결과가 항목을 모두 키로 맞춘 것과 같은지 무작위 변경으로 확인한다.
@Suite struct ListAlignmentTests {
    /// 실패를 다시 볼 수 있게 늘 같은 순서로 만든다.
    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    private let folder = URL(fileURLWithPath: "/private/tmp/나란히", isDirectory: true)

    private func item(_ name: String, size: Int64 = 1) -> FileItem {
        FileItem(url: folder.appendingPathComponent(name, isDirectory: false), name: name, isDirectory: false, size: size, kind: size % 2 == 0 ? "그림" : "문서")
    }

    /// 지우기, 끼우기, 고치기, 옮기기를 섞은 목록.
    private func edited(_ items: [FileItem], edits: Int, using generator: inout Generator) -> [FileItem] {
        var result = items
        for edit in 0..<edits {
            let index = result.isEmpty ? 0 : Int.random(in: 0..<result.count, using: &generator)
            switch Int.random(in: 0..<6, using: &generator) {
            case 0 where !result.isEmpty: result.remove(at: index)
            case 1: result.insert(item("새 파일 \(edit)-\(result.count)"), at: index)
            case 2 where !result.isEmpty: result[index] = item(result[index].name, size: 100 + Int64(edit))
            case 3 where !result.isEmpty: result.append(result.remove(at: index))
            case 4: result.removeSubrange(index..<min(index + 40, result.count))
            case 5 where !result.isEmpty: result[index] = item(result[index].name.decomposedStringWithCanonicalMapping)
            default: break
            }
        }
        return result
    }

    private func expected(_ old: [FileItem], _ new: [FileItem]) -> ItemListDiff {
        let before = Dictionary(uniqueKeysWithValues: old.map { (ItemListDiff.key(for: $0.url), $0) })
        let after = Set(new.map { ItemListDiff.key(for: $0.url) })
        return ItemListDiff(
            removedKeys: Set(before.keys).subtracting(after),
            inserted: new.filter { before[ItemListDiff.key(for: $0.url)] == nil },
            updated: new.filter { item in before[ItemListDiff.key(for: item.url)].map { $0 != item } ?? false })
    }

    private func expected(_ old: [String], _ new: [String]) -> RowChanges.Result? {
        let kept = Set(old).intersection(new)
        guard old.filter(kept.contains) == new.filter(kept.contains) else { return nil }
        return RowChanges.Result(
            removed: IndexSet(old.indices.filter { !kept.contains(old[$0]) }),
            inserted: IndexSet(new.indices.filter { !kept.contains(new[$0]) }))
    }

    @Test(arguments: [(0, 3), (5, 4), (300, 1), (300, 6), (700, 3), (700, 60)])
    func matchesComparisonByKey(count: Int, edits: Int) {
        var generator = Generator(state: UInt64(count * 1_000 + edits))
        for _ in 0..<6 {
            let old = (0..<count).map { item("사진 \($0).jpg") }
            let new = edited(old, edits: edits, using: &generator)
            #expect(ItemListDiff.between(old, new) == expected(old, new))

            let oldKeys = old.map { ItemListDiff.key(for: $0.url) }
            let newKeys = new.map { ItemListDiff.key(for: $0.url) }
            #expect(RowChanges.between(old: oldKeys, new: newKeys) == expected(oldKeys, newKeys))
        }
    }

    @Test func manyRowsRemovedTogether() throws {
        let keys = (0..<3_000).map(String.init)
        let result = try #require(RowChanges.between(old: keys, new: Array(keys[..<100] + keys[2_000...])))
        #expect(result.removed == IndexSet(100..<2_000))
        #expect(result.inserted.isEmpty)
    }

    @Test func reversedListStaysTheSameSet() {
        let items = (0..<2_000).map { item("\($0)") }
        #expect(ItemListDiff.between(items, items.reversed()).isEmpty)
        #expect(RowChanges.between(old: items.map(\.name), new: items.reversed().map(\.name)) == nil)
    }

    /// 앞 목록의 키를 다시 써도 새로 만든 것과 같다.
    @Test(arguments: [Grouping.none, .kind]) func reusedRowKeysAreTheSame(grouping: Grouping) {
        func sections(_ items: [FileItem]) -> [ItemSection] {
            ItemGrouper.sections(for: items, grouping: grouping, sortKey: .name, ascending: true)
        }
        var generator = Generator(state: 7)
        var items = (0..<400).map { item("사진 \($0).jpg", size: Int64($0)) }
        var rows = SectionedRows(sections: sections(items))
        for _ in 0..<20 {
            items = edited(items, edits: 3, using: &generator)
            let fresh = SectionedRows(sections: sections(items))
            rows = SectionedRows(sections: sections(items), reusing: rows)
            #expect(rows.rowKeys == fresh.rowKeys)
            #expect(rows.rows == fresh.rows)
            #expect(rows.items.allSatisfy { rows.row(of: $0.url) == fresh.row(of: $0.url) })
        }
    }

    /// 같은 항목이 두 번 오면 처음 것만 줄이 된다.
    @Test func duplicateItemKeepsTheFirstRow() {
        let section = ItemSection(id: "all", title: "", items: [item("a"), item("b"), item("a", size: 5)])
        let rows = SectionedRows(sections: [section])
        #expect(rows.items.map(\.name) == ["a", "b"])
        #expect(rows.row(of: folder.appendingPathComponent("a")) == 0)
        #expect(SectionedRows(sections: [section], reusing: rows).rowKeys == rows.rowKeys)
    }
}
