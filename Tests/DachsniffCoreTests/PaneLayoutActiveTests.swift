import Foundation
import Testing
@testable import DachsniffCore

@Suite("PaneLayout 활성 칸과 시각 순서")
struct PaneLayoutActiveTests {
    typealias F = PaneFixture

    /// sideBySide[stacked[A, C], B]: 시각 순서는 A, C, B. 활성은 C.
    private func nested() throws -> (PaneLayout, a: UUID, b: UUID, c: UUID) {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let c = try layout.requireSplit(a, axis: .stacked, url: F.c)
        return (layout, a, b, c)
    }

    @Test func panesAreListedInVisualOrder() throws {
        let (layout, a, b, c) = try nested()

        #expect(layout.panes.map(\.id) == [a, c, b])
        #expect(F.urls(layout) == [F.a, F.c, F.b])
    }

    @Test func topRightFollowsSplitsAndClosingPanesWithoutFollowingFocus() throws {
        var layout = PaneLayout(url: F.a)
        let left = layout.activePaneID
        #expect(layout.topRightPaneID == left)
        let top = try layout.requireSplit(left, axis: .sideBySide, url: F.b)
        let bottom = try layout.requireSplit(top, axis: .stacked, url: F.c)
        #expect(layout.activePaneID == bottom)
        #expect(layout.topRightPaneID == top)
        let corner = try layout.requireSplit(top, axis: .sideBySide, url: F.a)
        layout.activatePane(left)
        #expect(layout.topRightPaneID == corner)
        layout.closePane(corner)
        #expect(layout.topRightPaneID == top)
        layout.closePane(top)
        #expect(layout.topRightPaneID == bottom)
    }

    @Test func cycleForwardWraps() throws {
        var (layout, a, b, c) = try nested()
        #expect(layout.activatePane(a) == true)

        #expect(layout.activateNextPane() == c)
        #expect(layout.activateNextPane() == b)
        #expect(layout.activateNextPane() == a)
    }

    @Test func cycleBackwardWraps() throws {
        var (layout, a, b, c) = try nested()
        #expect(layout.activatePane(a) == true)

        #expect(layout.activatePreviousPane() == b)
        #expect(layout.activatePreviousPane() == c)
        #expect(layout.activePaneID == c)
    }

    @Test func cyclingSinglePaneStaysPut() {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID

        #expect(layout.activateNextPane() == a)
        #expect(layout.activatePreviousPane() == a)
    }

    @Test func activateUnknownPaneIsRefused() throws {
        var (layout, _, _, c) = try nested()

        #expect(layout.activatePane(UUID()) == false)
        #expect(layout.activatePane(layout.root.id) == false)
        #expect(layout.activePaneID == c)
    }

    @Test func lookupHelpers() throws {
        let (layout, a, b, c) = try nested()
        let outer = try #require(layout.root.split)
        let inner = try #require(outer.children[0].split)
        let tabC = try #require(layout.pane(id: c)?.selectedTab)

        #expect(layout.split(id: inner.id)?.axis == .stacked)
        #expect(layout.node(id: b)?.pane?.id == b)
        #expect(layout.parentSplit(of: a)?.id == inner.id)
        #expect(layout.parentSplit(of: b)?.id == outer.id)
        #expect(layout.parentSplit(of: outer.id) == nil)
        #expect(layout.pane(containingTab: tabC.id)?.id == c)
        #expect(layout.tab(id: tabC.id) == tabC)
        #expect(layout.pane(id: inner.id) == nil)
        #expect(layout.split(id: a) == nil)
        #expect(outer.index(ofChild: b) == 1)
    }
}
