import Foundation
import Testing
@testable import FinderPlusCore

@Suite("PaneLayout 분할")
struct PaneLayoutSplitTests {
    typealias F = PaneFixture

    @Test func startsWithOnePaneAndOneTab() {
        let layout = PaneLayout(url: F.a)

        #expect(layout.paneCount == 1)
        #expect(layout.activeTab.url == F.a)
        #expect(layout.root.pane != nil)
        #expect(layout.parentSplit(of: layout.activePaneID) == nil)
    }

    @Test func splitRootPaneCreatesTwoChildSplit() throws {
        var layout = PaneLayout(url: F.a)
        let original = layout.activePaneID

        let newID = try layout.requireSplit(original, axis: .sideBySide, url: F.b)

        let split = try #require(layout.root.split)
        #expect(split.axis == .sideBySide)
        #expect(split.children.map(\.id) == [original, newID])
        #expect(split.fractions == [0.5, 0.5])
        #expect(layout.activePaneID == newID)
        #expect(layout.pane(id: newID)?.tabs.map(\.url) == [F.b])
    }

    @Test func placementBeforePutsNewPaneFirst() throws {
        var layout = PaneLayout(url: F.a)
        let original = layout.activePaneID

        let newID = try layout.requireSplit(original, axis: .stacked, placement: .before, url: F.b)

        #expect(layout.root.split?.children.map(\.id) == [newID, original])
        #expect(layout.root.split?.axis == .stacked)
    }

    @Test func splitWithoutActivatingKeepsActivePane() throws {
        var layout = PaneLayout(url: F.a)
        let original = layout.activePaneID

        _ = try layout.requireSplit(original, axis: .sideBySide, url: F.b, activate: false)

        #expect(layout.activePaneID == original)
    }

    @Test func sameAxisAddsSiblingAndSharesFraction() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let rootID = layout.root.id

        let c = try layout.requireSplit(a, axis: .sideBySide, url: F.c)

        let split = try #require(layout.root.split)
        #expect(split.id == rootID)
        #expect(split.children.map(\.id) == [a, c, b])
        #expect(F.approximatelyEqual(split.fractions, [0.25, 0.25, 0.5]))
    }

    @Test func differentAxisNestsNewSplit() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)

        let c = try layout.requireSplit(b, axis: .stacked, url: F.c)

        let outer = try #require(layout.root.split)
        #expect(outer.fractions == [0.5, 0.5])
        let inner = try #require(outer.children[1].split)
        #expect(inner.axis == .stacked)
        #expect(inner.children.map(\.id) == [b, c])
        #expect(inner.fractions == [0.5, 0.5])
        #expect(layout.parentSplit(of: c)?.id == inner.id)
        #expect(layout.parentSplit(of: inner.id)?.id == outer.id)
    }

    @Test func splitUnknownPaneReturnsNilAndChangesNothing() {
        var layout = PaneLayout(url: F.a)
        let before = layout

        #expect(layout.splitPane(UUID(), axis: .sideBySide, url: F.b) == nil)
        #expect(layout == before)
    }

    @Test func repeatedSameAxisSplitsKeepFractionsValid() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        for _ in 0..<30 {
            _ = try layout.requireSplit(a, axis: .sideBySide, url: F.b, activate: false)
        }

        let split = try #require(layout.root.split)
        #expect(split.children.count == 31)
        #expect(F.sumsToOne(split.fractions))
        #expect(split.fractions.allSatisfy { $0 >= 1.0 / 31 - 1e-9 })
    }

    // MARK: - 탭을 옮기며 분할

    @Test func splitMovingTabCreatesPaneWithThatTab() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let tabB = try layout.requireTab(url: F.b)

        let newID = try layout.requireSplit(a, axis: .sideBySide, movingTab: tabB)

        #expect(layout.pane(id: a)?.tabs.map(\.url) == [F.a])
        #expect(layout.pane(id: newID)?.tabs.map(\.id) == [tabB])
        #expect(layout.activePaneID == newID)
    }

    @Test func splitMovingOnlyTabOfSamePaneIsRefused() {
        var layout = PaneLayout(url: F.a)
        let before = layout

        let (paneID, tabID) = (layout.activePaneID, layout.activeTab.id)

        #expect(layout.splitPane(paneID, axis: .sideBySide, movingTab: tabID) == nil)
        #expect(layout == before)
    }

    @Test func splitMovingOnlyTabOfOtherPaneClosesThatPane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let tabB = try #require(layout.pane(id: b)?.selectedTab.id)

        let newID = try layout.requireSplit(a, axis: .stacked, movingTab: tabB)

        #expect(layout.pane(id: b) == nil)
        #expect(layout.paneCount == 2)
        #expect(layout.root.split?.axis == .stacked)
        #expect(layout.root.split?.children.map(\.id) == [a, newID])
    }
}
