import Foundation
import Testing
@testable import FinderPlusCore

@Suite("PaneLayout 창 명령")
struct PaneLayoutInteractionTests {
    typealias F = PaneFixture

    /// 활성 칸에 탭 [A, B, C, D]를 만든다. 선택은 마지막 탭.
    private func fourTabs() throws -> (PaneLayout, [UUID]) {
        var layout = PaneLayout(url: F.a)
        var ids = [layout.activeTab.id]
        for url in [F.b, F.c, F.d] {
            ids.append(try layout.requireTab(url: url))
        }
        return (layout, ids)
    }

    // MARK: - 탭 끌어 놓기

    @Test func dropWithinPaneToTheRightUsesFinalIndex() throws {
        var (layout, ids) = try fourTabs()

        // A를 C와 D 사이(삽입 위치 3)에 놓으면 [B, C, A, D].
        let outcome = layout.dropTab(ids[0], onPane: layout.activePaneID, insertionIndex: 3)
        #expect(outcome == .moved(closedPaneID: nil))

        #expect(layout.activePane.tabs.map(\.id) == [ids[1], ids[2], ids[0], ids[3]])
        #expect(layout.activeTab.id == ids[0])
    }

    @Test func dropWithinPaneToTheLeftKeepsIndex() throws {
        var (layout, ids) = try fourTabs()

        layout.dropTab(ids[3], onPane: layout.activePaneID, insertionIndex: 1)

        #expect(layout.activePane.tabs.map(\.id) == [ids[0], ids[3], ids[1], ids[2]])
    }

    @Test func dropOnOwnPositionChangesNothing() throws {
        var (layout, ids) = try fourTabs()

        // 자기 앞(1)과 자기 뒤(2)는 모두 제자리다.
        layout.dropTab(ids[1], onPane: layout.activePaneID, insertionIndex: 1)
        #expect(layout.activePane.tabs.map(\.id) == ids)
        layout.dropTab(ids[1], onPane: layout.activePaneID, insertionIndex: 2)
        #expect(layout.activePane.tabs.map(\.id) == ids)
        // 끝(4)은 맨 뒤로 보낸다.
        layout.dropTab(ids[1], onPane: layout.activePaneID, insertionIndex: 4)
        #expect(layout.activePane.tabs.map(\.id) == [ids[0], ids[2], ids[3], ids[1]])
    }

    @Test func dropOnOtherPaneSelectsAndActivatesDestination() throws {
        var (layout, ids) = try fourTabs()
        let left = layout.activePaneID
        let right = try layout.requireSplit(left, axis: .sideBySide, url: F.home, activate: false)

        let outcome = layout.dropTab(ids[1], onPane: right, insertionIndex: 0)
        #expect(outcome == .moved(closedPaneID: nil))

        #expect(layout.pane(id: right)?.tabs.map(\.url) == [F.b, F.home])
        #expect(layout.pane(id: right)?.selectedTab.id == ids[1])
        #expect(layout.pane(id: left)?.tabs.map(\.id) == [ids[0], ids[2], ids[3]])
        #expect(layout.activePaneID == right)
    }

    @Test func droppingLastTabOfPaneClosesIt() throws {
        var layout = PaneLayout(url: F.a)
        let left = layout.activePaneID
        let leftTab = layout.activeTab.id
        let right = try layout.requireSplit(left, axis: .sideBySide, url: F.b)

        let outcome = layout.dropTab(leftTab, onPane: right, insertionIndex: 5)
        #expect(outcome == .moved(closedPaneID: left))

        #expect(layout.paneCount == 1)
        #expect(layout.activePane.tabs.map(\.url) == [F.b, F.a])
        #expect(layout.activeTab.id == leftTab)
    }

    @Test func dropWithUnknownIDsIsRejected() throws {
        var (layout, ids) = try fourTabs()
        let before = layout

        let unknownTab = layout.dropTab(UUID(), onPane: layout.activePaneID, insertionIndex: 0)
        let unknownPane = layout.dropTab(ids[0], onPane: UUID(), insertionIndex: 0)
        #expect(unknownTab == .notFound)
        #expect(unknownPane == .notFound)
        #expect(layout == before)
    }

    // MARK: - 번호로 탭 고르기

    @Test func shortcutNumbersPickTabsAndNineIsLast() throws {
        let (layout, ids) = try fourTabs()

        #expect(layout.tab(forShortcutNumber: 1)?.id == ids[0])
        #expect(layout.tab(forShortcutNumber: 4)?.id == ids[3])
        #expect(layout.tab(forShortcutNumber: 5) == nil)
        #expect(layout.tab(forShortcutNumber: 9)?.id == ids[3])
        #expect(layout.tab(forShortcutNumber: 0) == nil)
        #expect(layout.tab(forShortcutNumber: 10) == nil)
    }

    // MARK: - 크기 균등하게

    @Test func equalizeAllResetsEveryNestedSplit() throws {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        _ = try layout.requireSplit(b, axis: .stacked, url: F.c)
        let outer = try #require(layout.root.split)
        let inner = try #require(outer.children[1].split)
        layout.setFractions([0.2, 0.8], forSplit: outer.id)
        layout.setFractions([0.7, 0.3], forSplit: inner.id)

        #expect(layout.hasSplits)
        let equalized = layout.equalizeAllFractions()
        #expect(equalized)

        #expect(F.approximatelyEqual(layout.split(id: outer.id)?.fractions ?? [], [0.5, 0.5]))
        #expect(F.approximatelyEqual(layout.split(id: inner.id)?.fractions ?? [], [0.5, 0.5]))
    }

    @Test func equalizeWithoutSplitsReportsFalse() {
        var layout = PaneLayout(url: F.a)
        #expect(!layout.hasSplits)
        let equalized = layout.equalizeAllFractions()
        #expect(!equalized)
    }
}
