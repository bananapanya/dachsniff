import XCTest
@testable import FinderPlusCore

final class NavigationHistoryTests: XCTestCase {
    private let a = URL(fileURLWithPath: "/a", isDirectory: true)
    private let b = URL(fileURLWithPath: "/b", isDirectory: true)
    private let c = URL(fileURLWithPath: "/c", isDirectory: true)

    func testBackAndForward() {
        var history = NavigationHistory(start: a)
        history.visit(b)

        XCTAssertEqual(history.goBack(), a)
        XCTAssertEqual(history.current, a)
        XCTAssertEqual(history.goForward(), b)
        XCTAssertEqual(history.current, b)
    }

    func testVisitClearsForwardHistory() {
        var history = NavigationHistory(start: a)
        history.visit(b)
        history.goBack()
        history.visit(c)

        XCTAssertFalse(history.canGoForward)
        XCTAssertNil(history.goForward())
    }

    func testVisitingCurrentLocationAddsNoHistory() {
        var history = NavigationHistory(start: a)
        history.visit(a)

        XCTAssertFalse(history.canGoBack)
    }

    func testGoBackAtStartReturnsNil() {
        var history = NavigationHistory(start: a)

        XCTAssertNil(history.goBack())
        XCTAssertEqual(history.current, a)
    }
}
