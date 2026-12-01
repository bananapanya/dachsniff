import Foundation
import Testing
@testable import DachsniffCore

@Suite("PaneLayout 탭 내용 영역에 놓기")
struct PaneLayoutTabDropTests {
    typealias F = PaneFixture

    @Test func ownPaneCenterIsRefused() throws {
        var layout = PaneLayout(url: F.a)
        let pane = layout.activePaneID
        let tabB = try layout.requireTab(url: F.b)
        let before = layout

        #expect(!layout.canDropTab(tabB, onPane: pane, zone: .center))
        #expect(layout.dropTab(tabB, onPane: pane, zone: .center) == false)
        #expect(layout == before)
    }

    @Test func onlyTabOnOwnPaneIsRefusedEverywhere() {
        var layout = PaneLayout(url: F.a)
        let (pane, tab) = (layout.activePaneID, layout.activeTab.id)
        let before = layout

        for zone in PaneDropZone.allCases {
            #expect(!layout.canDropTab(tab, onPane: pane, zone: zone))
            #expect(layout.dropTab(tab, onPane: pane, zone: zone) == false)
        }
        #expect(layout == before)
    }

    @Test func unknownTabOrPaneIsRefused() {
        let layout = PaneLayout(url: F.a)
        #expect(!layout.canDropTab(UUID(), onPane: layout.activePaneID, zone: .left))
        #expect(!layout.canDropTab(layout.activeTab.id, onPane: UUID(), zone: .left))
    }

    @Test func edgeOfOwnPaneSplitsWithTheTab() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let tabB = try layout.requireTab(url: F.b)

        #expect(layout.dropTab(tabB, onPane: a, zone: .left) == true)

        let split = try #require(layout.root.split)
        #expect(split.axis == .sideBySide)
        #expect(split.children.last?.id == a)
        let newPane = try #require(split.children.first?.pane)
        #expect(newPane.tabs.map(\.id) == [tabB])
        #expect(layout.activePaneID == newPane.id)
        #expect(layout.pane(id: a)?.tabs.map(\.url) == [F.a])
    }

    @Test func bottomEdgeStacksAfter() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let tabB = try layout.requireTab(url: F.b)

        #expect(layout.dropTab(tabB, onPane: a, zone: .bottom) == true)

        let split = try #require(layout.root.split)
        #expect(split.axis == .stacked)
        #expect(split.children.first?.id == a)
    }

    @Test func centerOfOtherPaneAppendsSelectsAndActivates() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let tabC = try layout.requireTab(url: F.c, selecting: false)
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        _ = try layout.requireTab(url: F.d, toPane: b, selecting: false)
        layout.activatePane(a)

        #expect(layout.dropTab(tabC, onPane: b, zone: .center) == true)

        #expect(layout.pane(id: b)?.tabs.map(\.url) == [F.b, F.d, F.c])
        #expect(layout.pane(id: b)?.selectedTab.id == tabC)
        #expect(layout.activePaneID == b)
        #expect(layout.pane(id: a)?.tabs.map(\.url) == [F.a])
    }

    @Test func onlyTabOfOtherPaneClosesItsPane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let tabB = try #require(layout.pane(id: b)?.selectedTab.id)

        #expect(layout.canDropTab(tabB, onPane: a, zone: .center))
        #expect(layout.dropTab(tabB, onPane: a, zone: .center) == true)

        #expect(layout.paneCount == 1)
        #expect(layout.pane(id: a)?.tabs.map(\.url) == [F.a, F.b])
        #expect(layout.activePaneID == a)
    }
}
