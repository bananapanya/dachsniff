import Foundation
import Testing
@testable import DachsniffCore

@Suite struct LightweightNavigationTests {
    private func folder(_ name: String) -> URL {
        URL(fileURLWithPath: "/tmp/\(name)", isDirectory: true)
    }

    @Test func initialsMatchComposedAndDecomposedNames() {
        let name = "연말보고서.PDF"
        let query = FolderNameFilter("ㅂㄱㅅ  pdf")
        #expect(query.matches(name))
        #expect(query.matches(name.decomposedStringWithCanonicalMapping))
        #expect(FolderNameFilter("ᄇᄀᄉ").matches(name))
        #expect(FolderNameFilter("ㄲㅊ").matches("까치.png"))
        #expect(!query.matches("보고서.docx"))
        #expect(!query.matches("보-고서.pdf"))
        #expect(!FolderNameFilter("ㄱㅊ").matches("까치.png"))
    }

    @Test func allTermsRequiredInAnyOrder() {
        #expect(FolderNameFilter(" \t\n ").isEmpty)
        #expect(FolderNameFilter("pdf cafe").matches("CAFÉ 회의.PDF"))
        #expect(FolderNameFilter("ㅅㅈ 여행").matches("여행 사진.jpg"))
        #expect(!FolderNameFilter("ㅅㅈ 제주").matches("여행 사진.jpg"))
        #expect(!FolderNameFilter("사진").matches("사전"))
    }

    @Test func halfComposedKoreanKeepsMatching() {
        let name = "연말 보고서.pdf"
        // "보고서"를 치는 동안 입력란에 차례로 보이는 글자.
        for text in ["ㅂ", "보", "복", "보고", "보곳", "보고서", "보곳 PDF"] {
            #expect(FolderNameFilter(text).matches(name), "\(text)")
            #expect(FolderNameFilter(text).matches(name.decomposedStringWithCanonicalMapping), "\(text)")
        }
        #expect(!FolderNameFilter("복").matches("보리밭.png"))
        #expect(!FolderNameFilter("가").matches("까치.png"))
    }

    @Test func filteringKeepsOrderAndCancelsWithoutReturningPartialResults() throws {
        let root = folder("가상")
        let items = (0..<10_000).map { i in
            let name = i.isMultiple(of: 997) ? "사진\(i).png" : "문서\(i).txt"
            return FileItem(url: root.appendingPathComponent(name, isDirectory: false), name: name, isDirectory: false)
        }
        let query = FolderNameFilter("ㅅㅈ png")
        let result = try #require(query.filter(items, isCancelled: { false }))
        #expect(result.map(\.name) == stride(from: 0, to: items.count, by: 997).map { "사진\($0).png" })
        var checks = 0
        let cancelled = query.filter(items) {
            checks += 1
            return checks >= 2
        }
        #expect(cancelled == nil)
        #expect(checks == 2)
    }

    @Test func historyJumpsPreserveRepeatedPathsAndForwardOrder() {
        let a = folder("a"), b = folder("b"), c = folder("c")
        var history = NavigationHistory(start: a)
        history.visit(b)
        history.visit(a)
        history.visit(c)
        #expect(history.destinations(.back) == [a, b, a])
        let first = history.jump(.back, steps: 3)
        #expect(first == a)
        #expect(!history.canGoBack)
        #expect(history.destinations(.forward) == [b, a, c])
        let second = history.jump(.forward, steps: 2)
        #expect(second == a)
        #expect(history.destinations(.back) == [b, a])
        #expect(history.destinations(.forward) == [c])
    }

    @Test func invalidHistoryJumpDoesNotChangeStacks() {
        var history = NavigationHistory(start: folder("0"))
        for i in 1...30 { history.visit(folder(String(i))) }
        #expect(history.destinations(.back).count == 20)
        #expect(history.destinations(.back, limit: 2) == [folder("29"), folder("28")])
        #expect(history.destinations(.back, limit: -1).isEmpty)
        for steps in [-1, 0, 31] {
            let invalid = history.jump(.back, steps: steps)
            #expect(invalid == nil)
        }
        #expect(history.current == folder("30"))
        #expect(!history.canGoForward)
        let original = history.jump(.back, steps: 30)
        #expect(original == folder("0"))
    }

    @Test func paneTargetsRespectVisibleTabsAndVisualOrder() throws {
        let source = folder("a").appendingPathComponent("item", isDirectory: false)
        var layout = PaneLayout(url: folder("a"))
        let origin = layout.activePaneID
        #expect(layout.transferDestinations(for: [source], excluding: []).isEmpty)
        layout.splitPane(origin, axis: .sideBySide, url: folder("hidden"))
        let tab = layout.addTab(url: folder("b"))
        let visibleID = try #require(tab)
        layout.splitPane(layout.activePaneID, axis: .sideBySide, url: folder("c"))
        layout.splitPane(layout.activePaneID, axis: .sideBySide, url: URL(fileURLWithPath: "/private/tmp/a", isDirectory: true))
        layout.activatePane(origin)
        let targets = layout.transferDestinations(for: [source], excluding: [])
        #expect(targets.map(\.number) == [2, 3])
        #expect(targets.map(\.folder) == [folder("b"), folder("c")])
        #expect(layout.transferDestinations(for: [source], excluding: [visibleID]).map(\.number) == [3])
        let other = folder("c").appendingPathComponent("item", isDirectory: false)
        #expect(layout.transferDestinations(for: [source, other], excluding: [visibleID]).isEmpty)
        #expect(layout.transferDestinations(for: [], excluding: []).isEmpty)
    }

    @Test func paneCannotSendAFolderIntoItselfOrItsChildren() {
        var layout = PaneLayout(url: folder("src"))
        let original = layout.activePaneID
        for path in ["src/a", "src/a/nested", "src/ab"] {
            layout.splitPane(layout.activePaneID, axis: .sideBySide, url: folder(path))
        }
        layout.activatePane(original)
        let destinations = layout.transferDestinations(for: [folder("src/a")], excluding: [])
        #expect(destinations.map(\.folder) == [folder("src/ab")])
    }

    @Test func moveToVisiblePaneCanBeUndone() async throws {
        let box = try FileOperationSandbox()
        let source = try box.file("원본/문서.txt", "내용")
        let target = try box.folder("대상")
        var layout = PaneLayout(url: source.deletingLastPathComponent())
        layout.splitPane(layout.activePaneID, axis: .sideBySide, url: target, activate: false)
        let destination = try #require(layout.transferDestinations(for: [source], excluding: []).first)
        let moved = await box.run(.transfer([source], into: destination.folder, intent: .move))
        #expect(moved.failures.isEmpty)
        #expect(!box.exists("원본/문서.txt"))
        #expect(box.read("대상/문서.txt") == "내용")
        let undo = await box.undo()
        #expect(undo?.failures.isEmpty == true)
        #expect(box.read("원본/문서.txt") == "내용")
        #expect(!box.exists("대상/문서.txt"))
    }
}
