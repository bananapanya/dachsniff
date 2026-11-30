import Foundation
import Testing
@testable import FinderPlusCore

@Suite("마지막으로 닫은 창")
struct WorkspaceLastClosedTests {
    typealias F = PaneFixture

    private func window(_ url: URL, width: Double = 200) -> WindowState {
        WindowState(layout: PaneLayout(url: url), sidebarWidth: width, isSidebarVisible: false,
                    frame: WindowFrame(x: 10, y: 20, width: 800, height: 600))
    }

    @Test func roundTripsThroughJSON() throws {
        let state = WorkspaceState(windows: [window(F.a)], lastClosedWindow: window(F.b, width: 240))
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: data)
        #expect(decoded == state)
    }

    @Test func olderFilesWithoutTheKeyStillDecode() throws {
        let json = #"{"version":1,"windows":[]}"#
        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: Data(json.utf8))
        #expect(decoded.windows.isEmpty)
        #expect(decoded.lastClosedWindow == nil)
    }

    @Test func brokenLastClosedWindowIsDropped() throws {
        let json = #"{"version":1,"windows":[],"lastClosedWindow":{"layout":{"version":99}}}"#
        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: Data(json.utf8))
        #expect(decoded.lastClosedWindow == nil)
    }

    @Test func launchWithoutWindowsRestoresLastClosedWindow() {
        let closed = window(F.b)
        let state = WorkspaceState.restored(
            from: WorkspaceState(windows: [], lastClosedWindow: closed), fallbackURL: F.home) { _ in true }
        #expect(state.windows == [closed])
    }

    @Test func openWindowsWinOverLastClosed() {
        let open = window(F.a)
        let state = WorkspaceState.restored(
            from: WorkspaceState(windows: [open], lastClosedWindow: window(F.b)), fallbackURL: F.home) { _ in true }
        #expect(state.windows == [open])
    }

    @Test func reopenedWindowFallsBackToHomeForMissingFolders() {
        let state = WorkspaceState(windows: [], lastClosedWindow: window(F.c))
        let reopened = state.reopenedWindow(fallbackURL: F.home) { $0 != F.c }
        #expect(reopened.layout.activeTab.url == F.home)
        #expect(reopened.sidebarWidth == 200)
        #expect(WorkspaceState().reopenedWindow(fallbackURL: F.home).layout.activeTab.url == F.home)
    }
}
