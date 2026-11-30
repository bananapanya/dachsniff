import Foundation
import Testing
@testable import FinderPlusCore

@Suite("PaneLayout 저장 형식과 복구")
struct PaneLayoutCodableTests {
    typealias F = PaneFixture

    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    private func complexLayout() throws -> PaneLayout {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        _ = try layout.requireSplit(b, axis: .stacked, url: F.c)
        _ = try layout.requireTab(url: F.d, toPane: a, selecting: false)
        #expect(layout.setFractions([0.3, 0.7], forSplit: layout.root.id) == true)
        #expect(layout.activatePane(b) == true)
        return layout
    }

    // MARK: - 왕복

    @Test func roundTripPreservesEverything() throws {
        let layout = try complexLayout()

        #expect(try roundTrip(layout) == layout)
    }

    @Test func encodedJSONCarriesVersion() throws {
        let data = try JSONEncoder().encode(PaneLayout(url: F.a))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(object["version"] as? Int == PaneLayout.formatVersion)
    }

    @Test func windowAndWorkspaceRoundTrip() throws {
        let window = WindowState(
            layout: try complexLayout(),
            sidebarWidth: 240,
            isSidebarVisible: false,
            frame: WindowFrame(x: 10, y: 20, width: 800, height: 600)
        )
        let workspace = WorkspaceState(windows: [window, WindowState(layout: PaneLayout(url: F.home))])

        #expect(try roundTrip(workspace) == workspace)
    }

    // MARK: - 복구

    @Test func fractionCountMismatchBecomesEqual() throws {
        let root = F.splitJSON(children: [F.paneJSON(urls: ["file:///a/"]), F.paneJSON(urls: ["file:///b/"])],
                               fractions: [1])
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(layout.root.split?.fractions == [0.5, 0.5])
    }

    @Test func missingFractionsBecomeEqual() throws {
        let root = F.splitJSON(children: [F.paneJSON(urls: ["file:///a/"]), F.paneJSON(urls: ["file:///b/"])],
                               fractions: nil)
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(layout.root.split?.fractions == [0.5, 0.5])
    }

    @Test func fractionsNotSummingToOneAreNormalized() throws {
        let root = F.splitJSON(children: [F.paneJSON(urls: ["file:///a/"]), F.paneJSON(urls: ["file:///b/"])],
                               fractions: [3, 1])
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(layout.root.split?.fractions == [0.75, 0.25])
    }

    @Test func splitWithOneChildCollapses() throws {
        let paneID = UUID().uuidString
        let root = F.splitJSON(children: [F.paneJSON(id: paneID, urls: ["file:///a/"])], fractions: [1])
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(layout.root.pane?.id.uuidString == paneID)
    }

    @Test func emptySplitAndTablessPaneAreDroppedWithTheirFractions() throws {
        let emptySplit = F.splitJSON(axis: "stacked", children: [], fractions: [])
        let tabless = F.paneJSON(urls: [])
        let root = F.splitJSON(
            children: [F.paneJSON(urls: ["file:///a/"]), emptySplit, tabless, F.paneJSON(urls: ["file:///b/"])],
            fractions: [0.2, 0.3, 0.3, 0.2]
        )
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(F.urls(layout) == [F.a, F.b].map { URL(string: $0.absoluteString)! })
        #expect(layout.root.split?.fractions == [0.5, 0.5])
    }

    @Test func nestedSameAxisSplitIsFlattened() throws {
        let inner = F.splitJSON(children: [F.paneJSON(urls: ["file:///b/"]), F.paneJSON(urls: ["file:///c/"])],
                                fractions: [0.5, 0.5])
        let root = F.splitJSON(children: [F.paneJSON(urls: ["file:///a/"]), inner], fractions: [0.5, 0.5])
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        let split = try #require(layout.root.split)
        #expect(split.children.count == 3)
        #expect(F.approximatelyEqual(split.fractions, [0.5, 0.25, 0.25]))
    }

    @Test func selectedIndexOutOfRangeIsClamped() throws {
        let root = F.paneJSON(urls: ["file:///a/", "file:///b/"], selectedIndex: 7)
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(layout.activePane.selectedIndex == 1)
    }

    @Test func badTabIsDroppedButPaneKept() throws {
        let root = F.paneJSON(urls: ["https://example.com/", "file:///a/"], selectedIndex: 1)
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        #expect(layout.activePane.tabs.map(\.url.path) == ["/a"])
        #expect(layout.activePane.selectedIndex == 0)
    }

    @Test(arguments: [nil, "00000000-0000-0000-0000-000000000000", "not-a-uuid"])
    func unknownActivePaneFallsBackToFirstPane(activePaneID: String?) throws {
        let firstID = UUID().uuidString
        let root = F.splitJSON(
            children: [F.paneJSON(id: firstID, urls: ["file:///a/"]), F.paneJSON(urls: ["file:///b/"])],
            fractions: [0.5, 0.5]
        )
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root, activePaneID: activePaneID))

        #expect(layout.activePaneID.uuidString == firstID)
    }

    @Test func duplicateIDsAreMadeUnique() throws {
        let sharedID = UUID().uuidString
        let root = F.splitJSON(
            children: [F.paneJSON(id: sharedID, urls: ["file:///a/"]), F.paneJSON(id: sharedID, urls: ["file:///b/"])],
            fractions: [0.5, 0.5]
        )
        let layout = try F.decode(PaneLayout.self, F.layoutJSON(root: root))

        let ids = layout.panes.map(\.id)
        #expect(Set(ids).count == 2)
        #expect(ids[0].uuidString == sharedID)
    }

    // MARK: - 거부

    @Test(arguments: [
        F.layoutJSON(root: F.paneJSON(urls: ["file:///a/"]), version: 99),
        #"{"root":\#(F.paneJSON(urls: ["file:///a/"]))}"#,
        F.layoutJSON(root: F.paneJSON(urls: [])),
        F.layoutJSON(root: F.splitJSON(children: [], fractions: nil)),
        F.layoutJSON(root: #"{"kind":"window"}"#),
        F.layoutJSON(root: F.splitJSON(axis: "diagonal", children: [F.paneJSON(urls: ["file:///a/"])], fractions: nil)),
        "[]",
        "not json",
    ])
    func unrecoverableDataIsRejected(json: String) {
        #expect(throws: (any Error).self) {
            try F.decode(PaneLayout.self, json)
        }
    }

    // MARK: - 창 상태

    @Test func windowStateDefaultsWhenFieldsMissingOrInvalid() throws {
        let layoutJSON = F.layoutJSON(root: F.paneJSON(urls: ["file:///a/"]))
        let missing = try F.decode(WindowState.self, #"{"layout":\#(layoutJSON)}"#)
        let invalid = try F.decode(
            WindowState.self,
            #"{"layout":\#(layoutJSON),"sidebarWidth":-5,"isSidebarVisible":"yes","frame":{"x":0,"y":0,"width":0,"height":10}}"#
        )

        for state in [missing, invalid] {
            #expect(state.sidebarWidth == nil)
            #expect(state.isSidebarVisible)
            #expect(state.frame == nil)
        }
    }

    @Test func workspaceDropsCorruptWindowOnly() throws {
        let good = #"{"layout":\#(F.layoutJSON(root: F.paneJSON(urls: ["file:///a/"])))}"#
        let bad = #"{"layout":\#(F.layoutJSON(root: F.paneJSON(urls: [])))}"#
        let workspace = try F.decode(WorkspaceState.self, #"{"version":1,"windows":[\#(bad),\#(good)]}"#)

        #expect(workspace.windows.count == 1)
        #expect(throws: (any Error).self) {
            try F.decode(WorkspaceState.self, #"{"version":2,"windows":[\#(good)]}"#)
        }
    }

    // MARK: - 파일 시스템 정리

    @Test func sanitizeReplacesMissingDirectories() throws {
        var layout = try complexLayout()
        let before = layout
        let existing: Set<URL> = [F.a, F.c]

        let replaced = layout.sanitize(fallbackURL: F.home) { existing.contains($0) }

        #expect(replaced == 2)
        #expect(layout.panes.flatMap(\.tabs).map(\.url) == [F.a, F.home, F.home, F.c])
        #expect(layout.panes.map(\.id) == before.panes.map(\.id))
        #expect(layout.activePaneID == before.activePaneID)
    }

    @Test func workspaceSanitizeCoversAllWindows() {
        var workspace = WorkspaceState(windows: [
            WindowState(layout: PaneLayout(url: F.a)),
            WindowState(layout: PaneLayout(url: F.b)),
        ])

        #expect(workspace.sanitize(fallbackURL: F.home) { $0 == F.a } == 1)
        #expect(workspace.windows.map(\.layout.activeTab.url) == [F.a, F.home])
    }

    @Test func defaultDirectoryPredicate() {
        #expect(PaneLayout.directoryExists(FileManager.default.temporaryDirectory))
        #expect(!PaneLayout.directoryExists(URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")))
    }
}
