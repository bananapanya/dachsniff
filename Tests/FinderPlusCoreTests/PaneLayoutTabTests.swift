import Foundation
import Testing
@testable import FinderPlusCore

@Suite("PaneLayout 탭")
struct PaneLayoutTabTests {
    typealias F = PaneFixture

    /// 활성 칸에 탭 [A, B, C, D]를 만들고 `selected`를 선택한다.
    private func fourTabs(selected: Int) throws -> (PaneLayout, [UUID]) {
        var layout = PaneLayout(url: F.a)
        var ids = [layout.activeTab.id]
        for url in [F.b, F.c, F.d] {
            ids.append(try layout.requireTab(url: url))
        }
        #expect(layout.selectTab(ids[selected]) == true)
        return (layout, ids)
    }

    // MARK: - 추가

    @Test func addTabInsertsAfterSelectionAndSelects() throws {
        var (layout, ids) = try fourTabs(selected: 1)

        let new = try layout.requireTab(url: F.home)

        #expect(layout.activePane.tabs.map(\.id) == [ids[0], ids[1], new, ids[2], ids[3]])
        #expect(layout.activeTab.id == new)
    }

    @Test func addTabInBackgroundKeepsSelection() throws {
        var (layout, ids) = try fourTabs(selected: 1)

        let new = try layout.requireTab(url: F.home, selecting: false)

        #expect(layout.activePane.tabs[2].id == new)
        #expect(layout.activeTab.id == ids[1])
    }

    @Test func addTabToOtherPaneDoesNotChangeActivePane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b, activate: false)

        let new = try layout.requireTab(url: F.c, toPane: b)

        #expect(layout.pane(containingTab: new)?.id == b)
        #expect(layout.activePaneID == a)
        #expect(layout.addTab(url: F.c, toPane: UUID()) == nil)
    }

    // MARK: - 닫기

    @Test func closingSelectedTabSelectsRightNeighbour() throws {
        var (layout, ids) = try fourTabs(selected: 1)

        #expect(layout.closeTab(ids[1]) == .closedTab(paneID: layout.activePaneID))

        #expect(layout.activeTab.id == ids[2])
    }

    @Test func closingSelectedLastTabSelectsLeftNeighbour() throws {
        var (layout, ids) = try fourTabs(selected: 3)

        #expect(layout.closeTab(ids[3]) == .closedTab(paneID: layout.activePaneID))

        #expect(layout.activeTab.id == ids[2])
    }

    @Test func closingTabBeforeSelectionKeepsSelectedTab() throws {
        var (layout, ids) = try fourTabs(selected: 2)

        #expect(layout.closeTab(ids[0]) == .closedTab(paneID: layout.activePaneID))

        #expect(layout.activeTab.id == ids[2])
        #expect(layout.activePane.selectedIndex == 1)
    }

    @Test func closingLastTabOfPaneClosesPane() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let tabB = try #require(layout.pane(id: b)?.selectedTab.id)

        #expect(layout.closeTab(tabB) == .closedPane(paneID: b))

        #expect(layout.paneCount == 1)
        #expect(layout.activePaneID == a)
    }

    @Test func closingLastTabOfLastPaneIsRefused() {
        var layout = PaneLayout(url: F.a)
        let before = layout

        let only = layout.activeTab.id

        #expect(layout.closeTab(only) == .refusedLastTab)
        #expect(layout == before)
        #expect(layout.closeTab(UUID()) == .notFound)
    }

    // MARK: - 선택

    @Test func selectTabAndCycle() throws {
        var (layout, ids) = try fourTabs(selected: 3)

        #expect(layout.selectNextTab() == true)
        #expect(layout.activeTab.id == ids[0])
        #expect(layout.selectPreviousTab() == true)
        #expect(layout.activeTab.id == ids[3])
        #expect(layout.selectTab(UUID()) == false)
    }

    @Test func cyclingSingleTabIsRefused() {
        var layout = PaneLayout(url: F.a)

        #expect(layout.selectNextTab() == false)
        #expect(layout.selectPreviousTab() == false)
    }

    // MARK: - 옮기기

    @Test func reorderWithinPaneKeepsSelection() throws {
        var (layout, ids) = try fourTabs(selected: 1)
        let paneID = layout.activePaneID

        #expect(layout.moveTab(ids[0], toPane: paneID, at: 3) == .moved(closedPaneID: nil))
        #expect(layout.activePane.tabs.map(\.id) == [ids[1], ids[2], ids[3], ids[0]])
        #expect(layout.activeTab.id == ids[1])

        #expect(layout.moveTab(ids[3], toPane: paneID, at: 99) == .moved(closedPaneID: nil))
        #expect(layout.activePane.tabs.map(\.id) == [ids[1], ids[2], ids[0], ids[3]])
    }

    @Test func moveTabToOtherPane() throws {
        var (layout, ids) = try fourTabs(selected: 1)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.home, activate: false)

        #expect(layout.moveTab(ids[1], toPane: b, at: 0) == .moved(closedPaneID: nil))

        let destination = try #require(layout.pane(id: b))
        #expect(destination.tabs.first?.id == ids[1])
        #expect(destination.selectedTab.id == ids[1])
        #expect(layout.pane(id: a)?.tabs.map(\.id) == [ids[0], ids[2], ids[3]])
        #expect(layout.pane(id: a)?.selectedTab.id == ids[2])
        #expect(layout.activePaneID == a)
    }

    @Test func movingOnlyTabClosesSourcePaneAndActivatesDestination() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        let tabB = try #require(layout.pane(id: b)?.selectedTab.id)

        #expect(layout.moveTab(tabB, toPane: a, at: 99) == .moved(closedPaneID: b))

        #expect(layout.paneCount == 1)
        #expect(layout.activePaneID == a)
        #expect(layout.activePane.tabs.map(\.url) == [F.a, F.b])
        #expect(layout.activeTab.id == tabB)
    }

    @Test func moveTabUnknownIsNotFound() throws {
        var layout = PaneLayout(url: F.a)

        let (paneID, tabID) = (layout.activePaneID, layout.activeTab.id)

        #expect(layout.moveTab(UUID(), toPane: paneID, at: 0) == .notFound)
        #expect(layout.moveTab(tabID, toPane: UUID(), at: 0) == .notFound)
    }

    // MARK: - 탐색

    @Test func updateTabURL() throws {
        var (layout, ids) = try fourTabs(selected: 0)

        #expect(layout.updateTabURL(ids[2], to: F.home) == true)

        #expect(layout.tab(id: ids[2])?.url == F.home)
        #expect(layout.updateTabURL(UUID(), to: F.home) == false)
    }
}
