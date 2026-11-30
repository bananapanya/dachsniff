import Foundation
import Testing
@testable import FinderPlusCore

@Suite("PaneLayout 칸 닫기")
struct PaneLayoutCloseTests {
    typealias F = PaneFixture

    @Test func lastPaneCannotBeClosed() {
        var layout = PaneLayout(url: F.a)
        let before = layout

        let only = layout.activePaneID

        #expect(layout.closePane(only) == .refusedLastPane)
        #expect(layout == before)
    }

    @Test func unknownPaneIsNotFound() {
        var layout = PaneLayout(url: F.a)

        #expect(layout.closePane(UUID()) == .notFound)
    }

    @Test func closingDownToOnePaneLeavesBarePane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let c = try layout.requireSplit(b, axis: .stacked, url: F.c)

        #expect(layout.closePane(b) == .closed)
        #expect(layout.closePane(c) == .closed)

        #expect(layout.root == .pane(try #require(layout.pane(id: a))))
        #expect(layout.activePaneID == a)
        #expect(layout.closePane(a) == .refusedLastPane)
    }

    @Test func siblingsAbsorbFractionProportionally() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let c = try layout.requireSplit(b, axis: .sideBySide, url: F.c)
        let splitID = layout.root.id
        #expect(layout.setFractions([0.5, 0.3, 0.2], forSplit: splitID) == true)

        #expect(layout.closePane(a) == .closed)

        let split = try #require(layout.root.split)
        #expect(split.children.map(\.id) == [b, c])
        #expect(F.approximatelyEqual(split.fractions, [0.6, 0.4]))
    }

    @Test func collapseThenFlattenSameAxis() throws {
        // sideBySide[A, stacked[B, sideBySide[X, Y]]] 에서 B를 닫으면
        // stacked가 sideBySide[X, Y]로 접히고, 이것이 바깥 sideBySide에 펼쳐진다.
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let x = try layout.requireSplit(b, axis: .stacked, url: F.c)
        let y = try layout.requireSplit(x, axis: .sideBySide, url: F.d)
        let rootID = layout.root.id

        #expect(layout.closePane(b) == .closed)

        let split = try #require(layout.root.split)
        #expect(split.id == rootID)
        #expect(split.axis == .sideBySide)
        #expect(split.children.map(\.id) == [a, x, y])
        #expect(split.children.allSatisfy { $0.pane != nil })
        #expect(F.approximatelyEqual(split.fractions, [0.5, 0.25, 0.25]))
    }

    @Test func closingActivePaneActivatesPreviousSiblingLastPane() throws {
        // sideBySide[stacked[A, C], B]: B를 닫으면 앞 형제의 마지막 칸 C가 활성이 된다.
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let c = try layout.requireSplit(a, axis: .stacked, url: F.c)
        #expect(layout.activatePane(b) == true)

        #expect(layout.closePane(b) == .closed)

        #expect(layout.activePaneID == c)
    }

    @Test func closingFirstActivePaneActivatesNextSiblingFirstPane() throws {
        // sideBySide[A, stacked[B, C]]: A를 닫으면 뒤 형제의 첫 칸 B가 활성이 된다.
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        _ = try layout.requireSplit(b, axis: .stacked, url: F.c)
        #expect(layout.activatePane(a) == true)

        #expect(layout.closePane(a) == .closed)

        #expect(layout.activePaneID == b)
        #expect(layout.root.split?.axis == .stacked)
    }

    @Test func closingInactivePaneKeepsActivePane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b, activate: false)

        #expect(layout.closePane(b) == .closed)

        #expect(layout.activePaneID == a)
    }
}
