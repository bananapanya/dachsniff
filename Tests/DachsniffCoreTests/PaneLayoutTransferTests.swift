import Foundation
import Testing
@testable import DachsniffCore

@Suite("PaneLayout 창 사이 탭 옮기기")
struct PaneLayoutTransferTests {
    typealias F = PaneFixture

    @Test func initWithTabKeepsTabID() {
        let tab = PaneTab(url: F.a)
        let layout = PaneLayout(tab: tab)
        #expect(layout.paneCount == 1)
        #expect(layout.activeTab == tab)
        #expect(layout.tabCount == 1)
    }

    @Test func detachKeepsOtherTabs() throws {
        var layout = PaneLayout(url: F.a)
        let tabB = try layout.requireTab(url: F.b)

        let outcome = layout.detachTabForTransfer(tabB)

        #expect(outcome == .detached(PaneTab(id: tabB, url: F.b), closedPaneID: nil))
        #expect(layout.tabCount == 1)
        #expect(layout.activeTab.url == F.a)
    }

    @Test func detachLastTabOfPaneClosesPane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let tabB = try #require(layout.pane(id: b)?.selectedTab.id)

        let outcome = layout.detachTabForTransfer(tabB)

        #expect(outcome == .detached(PaneTab(id: tabB, url: F.b), closedPaneID: b))
        #expect(layout.paneCount == 1)
        #expect(layout.activePaneID == a)
    }

    @Test func detachOnlyTabLeavesLayoutAndReportsLastTab() {
        var layout = PaneLayout(url: F.a)
        let before = layout
        let tab = layout.activeTab

        #expect(layout.detachTabForTransfer(tab.id) == .lastTab(tab))
        #expect(layout == before)
        #expect(layout.detachTabForTransfer(UUID()) == .notFound)
    }

    @Test func insertIntoPaneSelectsAndActivates() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        layout.activatePane(a)
        let incoming = PaneTab(url: F.c)

        #expect(layout.insertTab(incoming, intoPane: b, at: 0) == true)

        #expect(layout.pane(id: b)?.tabs.first?.id == incoming.id)
        #expect(layout.pane(id: b)?.tabs.count == 2)
        #expect(layout.pane(id: b)?.selectedTab.id == incoming.id)
        #expect(layout.activePaneID == b)
    }

    @Test func insertClampsIndexAndRefusesDuplicatesOrMissingPane() {
        var layout = PaneLayout(url: F.a)
        let pane = layout.activePaneID
        let incoming = PaneTab(url: F.b)

        #expect(layout.insertTab(incoming, intoPane: pane, at: 99) == true)
        #expect(layout.activePane.tabs.last?.id == incoming.id)
        let before = layout
        #expect(layout.insertTab(incoming, intoPane: pane, at: 0) == false)
        #expect(layout.insertTab(PaneTab(url: F.c), intoPane: UUID(), at: 0) == false)
        #expect(layout == before)
    }

    @Test func insertOnEdgeMakesNewPaneWithSameTabID() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let incoming = PaneTab(url: F.b)

        let inserted = layout.insertTab(incoming, onPane: a, zone: .top)
        let newID = try #require(inserted)

        let split = try #require(layout.root.split)
        #expect(split.axis == .stacked)
        #expect(split.children.map(\.id) == [newID, a])
        #expect(layout.pane(id: newID)?.tabs == [incoming])
        #expect(layout.activePaneID == newID)
    }

    @Test func insertOnCenterAppends() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        _ = try layout.requireTab(url: F.b, selecting: false)
        let incoming = PaneTab(url: F.c)

        #expect(layout.insertTab(incoming, onPane: a, zone: .center) == a)
        #expect(layout.activePane.tabs.map(\.url) == [F.a, F.b, F.c])
        #expect(layout.activeTab.id == incoming.id)
    }

    @Test func splitInsertingRefusesDuplicateID() {
        var layout = PaneLayout(url: F.a)
        let before = layout
        #expect(layout.splitPane(layout.activePaneID, axis: .sideBySide, insertingTab: layout.activeTab) == nil)
        #expect(layout.insertTab(PaneTab(url: F.b), onPane: UUID(), zone: .left) == nil)
        #expect(layout == before)
    }

    @Test func roundTripBetweenTwoLayoutsKeepsInvariants() throws {
        var source = PaneLayout(url: F.a)
        let tabB = try source.requireTab(url: F.b)
        var destination = PaneLayout(url: F.c)

        guard case .detached(let tab, _) = source.detachTabForTransfer(tabB) else {
            Issue.record("떼지 못함")
            return
        }
        let inserted = destination.insertTab(tab, onPane: destination.activePaneID, zone: .right)
        let newPane = try #require(inserted)

        #expect(source.tab(id: tabB) == nil)
        #expect(destination.tab(id: tabB)?.url == F.b)
        #expect(destination.activePaneID == newPane)
        #expect(source.tabCount + destination.tabCount == 3)
    }
}
