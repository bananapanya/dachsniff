import Testing
import Foundation
@testable import DachsniffCore

@Suite struct NavigationHistoryTests {
    private let a = URL(fileURLWithPath: "/a", isDirectory: true)
    private let b = URL(fileURLWithPath: "/b", isDirectory: true)
    private let c = URL(fileURLWithPath: "/c", isDirectory: true)

    @Test func restoresOnlyBoundedListExpansion() {
        var history = NavigationHistory(start: a)
        let paths = (0..<100).map { a.appendingPathComponent(String($0), isDirectory: true) }
        history.position = .init(mode: .list, horizontal: 0, vertical: 30, selection: [paths[0]], expandedFolders: paths)
        history.visit(b)
        history.position = .init(mode: .icon, horizontal: 0, vertical: 0, selection: [], expandedFolders: paths)
        history.goBack()
        #expect(history.position?.expandedFolders == Array(paths.prefix(NavigationHistory.Position.expansionLimit)))
        #expect(history.position?.selection == [paths[0]])
        history.goForward()
        #expect(history.position?.expandedFolders == [])
    }

    @Test func backAndForward() {
        var history = NavigationHistory(start: a)
        history.visit(b)

        #expect(history.goBack() == a)
        #expect(history.current == a)
        #expect(history.goForward() == b)
        #expect(history.current == b)
    }

    @Test func visitClearsForwardHistory() {
        var history = NavigationHistory(start: a)
        history.visit(b)
        history.goBack()
        history.visit(c)

        #expect(!history.canGoForward)
        #expect(history.goForward() == nil)
    }

    @Test func visitingCurrentLocationAddsNoHistory() {
        var history = NavigationHistory(start: a)
        history.visit(a)

        #expect(!history.canGoBack)
    }

    @Test func goBackAtStartReturnsNil() {
        var history = NavigationHistory(start: a)

        #expect(history.goBack() == nil)
        #expect(history.current == a)
    }

    @Test func restoresEachVisitEvenWhenTheSameFolderAppearsTwice() {
        var history = NavigationHistory(start: a)
        let first = NavigationHistory.Position(mode: .gallery, horizontal: 80, vertical: 0, selection: [b, c])
        let second = NavigationHistory.Position(mode: .list, horizontal: 0, vertical: 320, selection: [b])
        history.position = first
        history.visit(b)
        #expect(history.position == nil)
        history.visit(a)
        history.position = second
        history.visit(a)
        history.visit(c)
        history.jump(.back, steps: 3)
        #expect(history.position == first)
        history.jump(.forward, steps: 2)
        #expect(history.position == second)
        history.goForward()
        #expect(history.position == nil)
    }

    @Test func discardsOldPositionsWithoutDiscardingPaths() {
        var history = NavigationHistory(start: a)
        let position = NavigationHistory.Position(mode: .icon, horizontal: 0, vertical: 12, selection: [b])
        for index in 1...21 {
            history.position = position
            history.visit(a.appendingPathComponent(String(index), isDirectory: true))
        }
        history.jump(.back, steps: 20)
        #expect(history.position == position)
        history.goBack()
        #expect(history.current == a)
        #expect(history.position == nil)
        history.visit(c)
        #expect(!history.canGoForward)
        #expect(history.position == nil)
    }

    @Test func largeSelectionsAreNeverPartiallyRestored() {
        let urls = Array(repeating: a, count: NavigationHistory.Position.selectionLimit)
        let full = NavigationHistory.Position(mode: .list, horizontal: 0, vertical: 88, selection: urls)
        let large = NavigationHistory.Position(mode: .list, horizontal: 0, vertical: 88, selection: urls + [b])
        #expect(full.selection == urls)
        #expect(large.selection.isEmpty)
        #expect(large.vertical == 88)
    }
}
