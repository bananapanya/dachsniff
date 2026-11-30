import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct NavigationHistoryTests {
    private let a = URL(fileURLWithPath: "/a", isDirectory: true)
    private let b = URL(fileURLWithPath: "/b", isDirectory: true)
    private let c = URL(fileURLWithPath: "/c", isDirectory: true)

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
}
