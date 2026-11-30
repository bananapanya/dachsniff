import Foundation
import Testing
@testable import FinderPlusCore

@Suite("WorkspaceState 복원")
struct WorkspaceRestoreTests {
    typealias F = PaneFixture

    @Test func missingStateStartsWithOneHomeWindow() {
        let state = WorkspaceState.restored(from: nil, fallbackURL: F.home) { _ in true }

        #expect(state.windows.count == 1)
        #expect(state.windows[0].layout.paneCount == 1)
        #expect(state.windows[0].layout.activeTab.url == F.home)
        #expect(state.windows[0].isSidebarVisible)
    }

    @Test func stateWithoutWindowsStartsWithOneHomeWindow() {
        let state = WorkspaceState.restored(from: WorkspaceState(windows: []), fallbackURL: F.home) { _ in true }

        #expect(state.windows.count == 1)
        #expect(state.windows[0].layout.activeTab.url == F.home)
    }

    @Test func missingFoldersFallBackToHomeAndLayoutIsKept() throws {
        var layout = PaneLayout(url: F.a)
        _ = try layout.requireTab(url: F.b)
        _ = try layout.requireSplit(layout.activePaneID, axis: .stacked, url: F.c)
        let window = WindowState(layout: layout, sidebarWidth: 210, isSidebarVisible: false)

        let state = WorkspaceState.restored(from: WorkspaceState(windows: [window]), fallbackURL: F.home) { url in
            url != F.b
        }

        let restored = state.windows[0]
        #expect(restored.layout.paneCount == 2)
        #expect(restored.layout.panes[0].tabs.map(\.url) == [F.a, F.home])
        #expect(restored.layout.panes[1].tabs.map(\.url) == [F.c])
        #expect(restored.sidebarWidth == 210)
        #expect(!restored.isSidebarVisible)
    }
}
