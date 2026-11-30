import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct PathCompletionStateTests {
    private func candidate(_ name: String, in directory: String = "/Users/me/") -> PathCompletion.Candidate {
        PathCompletion.Candidate(name: name, text: directory + name + "/", url: URL(fileURLWithPath: directory + name))
    }

    private func completion(_ names: [String], prefix: String) -> PathCompletion {
        PathCompletion(candidates: names.map { candidate($0) }, commonPrefix: prefix)
    }

    /// `text`를 입력하고 그 결과까지 받은 상태.
    private func typed(_ text: String, _ names: [String], prefix: String? = nil) -> PathCompletionState {
        var state = PathCompletionState()
        _ = state.textDidChange(text)
        _ = state.receive(completion(names, prefix: prefix ?? text), for: text)
        return state
    }

    private func typedD() -> PathCompletionState {
        typed("/Users/me/D", ["Desktop", "Documents", "Downloads"])
    }

    // MARK: - 입력과 결과

    @Test func typingRequestsDebouncedQuery() {
        var state = PathCompletionState()
        #expect(state.textDidChange("/Us") == PathCompletionQuery(text: "/Us", immediate: false))
        #expect(state.textDidChange("~/D") == PathCompletionQuery(text: "~/D", immediate: false))
        #expect(!state.isOpen)
    }

    @Test func nonPathInputClosesWithoutQuery() {
        var state = typedD()
        #expect(state.textDidChange("abc") == nil)
        #expect(state.textDidChange("") == nil)
        #expect(!state.isOpen)
        #expect(state.candidates.isEmpty)
    }

    @Test func freshResultOpensPopupWithoutHighlight() {
        let state = typedD()
        #expect(state.isOpen)
        #expect(state.isFresh)
        #expect(state.highlightedIndex == nil)
    }

    @Test func staleResultIsIgnored() {
        var state = PathCompletionState()
        _ = state.textDidChange("/Users/me/D")
        _ = state.textDidChange("/Users/me/Do")
        #expect(state.receive(completion(["Desktop"], prefix: "/Users/me/Desktop/"), for: "/Users/me/D") == nil)
        #expect(!state.isOpen)
    }

    @Test func previousCandidatesStayVisibleUntilNewResult() {
        var state = typedD()
        _ = state.textDidChange("/Users/me/Do")
        #expect(state.isOpen)
        #expect(!state.isFresh)
        #expect(state.candidates.count == 3)
    }

    @Test func emptyResultCloses() {
        let state = typed("/nothing/x", [])
        #expect(!state.isOpen)
    }

    // MARK: - 화살표

    @Test func downAndUpMoveHighlightAndClamp() {
        var state = typedD()
        #expect(state.handle(.down).handled)
        #expect(state.highlightedIndex == 0)
        _ = state.handle(.down)
        _ = state.handle(.down)
        _ = state.handle(.down)
        #expect(state.highlightedIndex == 2)
        _ = state.handle(.up)
        #expect(state.highlightedIndex == 1)
        _ = state.handle(.up)
        _ = state.handle(.up)
        #expect(state.highlightedIndex == nil)
    }

    @Test func upFromNothingHighlightsLast() {
        var state = typedD()
        _ = state.handle(.up)
        #expect(state.highlightedIndex == 2)
    }

    @Test func arrowsWithoutCandidates() {
        var state = PathCompletionState()
        _ = state.textDidChange("/Users/me/D")
        #expect(state.handle(.up) == .unhandled)
        #expect(state.handle(.down) == PathCompletionResponse(
            handled: true, query: PathCompletionQuery(text: "/Users/me/D", immediate: true)))
    }

    @Test func typingResetsHighlight() {
        var state = typedD()
        _ = state.handle(.down)
        _ = state.textDidChange("/Users/me/Do")
        #expect(state.highlightedIndex == nil)
    }

    // MARK: - Tab

    @Test func tabCompletesCommonPrefixAndQueriesAgain() {
        var state = typed("/Users/me/Do", ["Docs", "Documents"], prefix: "/Users/me/Doc")
        let response = state.handle(.tab)
        #expect(response == PathCompletionResponse(
            handled: true, newText: "/Users/me/Doc",
            query: PathCompletionQuery(text: "/Users/me/Doc", immediate: true)))
        #expect(state.text == "/Users/me/Doc")
    }

    @Test func tabWithSingleCandidateEntersFolder() {
        var state = typed("/Users/me/Dow", ["Downloads"], prefix: "/Users/me/Downloads/")
        #expect(state.handle(.tab).newText == "/Users/me/Downloads/")
    }

    @Test func tabWithoutProgressReopensDismissedPopup() {
        var state = typedD()
        _ = state.handle(.cancel)
        #expect(!state.isOpen)
        #expect(state.handle(.tab) == PathCompletionResponse(handled: true))
        #expect(state.isOpen)
    }

    @Test func tabUsesHighlightedCandidate() {
        var state = typedD()
        _ = state.handle(.down)
        _ = state.handle(.down)
        let response = state.handle(.tab)
        #expect(response.newText == "/Users/me/Documents/")
        #expect(response.query == PathCompletionQuery(text: "/Users/me/Documents/", immediate: true))
        #expect(state.highlightedIndex == nil)
    }

    @Test func tabBeforeResultsWaitsForThem() {
        var state = PathCompletionState()
        _ = state.textDidChange("/Users/me/Dow")
        let response = state.handle(.tab)
        #expect(response == PathCompletionResponse(
            handled: true, query: PathCompletionQuery(text: "/Users/me/Dow", immediate: true)))

        let applied = state.receive(completion(["Downloads"], prefix: "/Users/me/Downloads/"), for: "/Users/me/Dow")
        #expect(applied?.newText == "/Users/me/Downloads/")
        #expect(state.text == "/Users/me/Downloads/")
    }

    @Test func typingCancelsPendingTab() {
        var state = PathCompletionState()
        _ = state.textDidChange("/Users/me/Dow")
        _ = state.handle(.tab)
        _ = state.textDidChange("/Users/me/Down")
        #expect(state.receive(completion(["Downloads"], prefix: "/Users/me/Downloads/"), for: "/Users/me/Down") == nil)
        #expect(state.text == "/Users/me/Down")
    }

    @Test func tabIsAlwaysHandledEvenForPlainText() {
        var state = PathCompletionState()
        _ = state.textDidChange("abc")
        #expect(state.handle(.tab) == PathCompletionResponse(handled: true))
    }

    // MARK: - Return, Esc

    @Test func returnAcceptsHighlightedCandidateAndPassesThrough() {
        var state = typedD()
        _ = state.handle(.down)
        let response = state.handle(.accept)
        #expect(response == PathCompletionResponse(handled: false, newText: "/Users/me/Desktop/"))
        #expect(!state.isOpen)
    }

    @Test func returnWithoutHighlightKeepsTypedText() {
        var state = typedD()
        #expect(state.handle(.accept) == .unhandled)
        #expect(!state.isOpen)
    }

    @Test func escClosesPopupFirstThenPassesThrough() {
        var state = typedD()
        _ = state.handle(.down)
        #expect(state.handle(.cancel) == PathCompletionResponse(handled: true))
        #expect(!state.isOpen)
        #expect(state.highlightedIndex == nil)
        #expect(state.handle(.cancel) == .unhandled)
    }

    @Test func downReopensDismissedPopupWithFirstHighlighted() {
        var state = typedD()
        _ = state.handle(.cancel)
        #expect(state.handle(.down).handled)
        #expect(state.isOpen)
        #expect(state.highlightedIndex == 0)
    }

    @Test func returnAfterEscDoesNotAcceptHiddenHighlight() {
        var state = typedD()
        _ = state.handle(.down)
        _ = state.handle(.cancel)
        #expect(state.handle(.accept).newText == nil)
    }

    // MARK: - 클릭, 종료

    @Test func choosingCandidateFillsAndQueriesNextLevel() {
        var state = typedD()
        let response = state.choose(2)
        #expect(response.newText == "/Users/me/Downloads/")
        #expect(response.query?.immediate == true)
        #expect(state.choose(99) == PathCompletionResponse(handled: true))
    }

    @Test func resetClearsEverything() {
        var state = typedD()
        state.reset()
        #expect(state == PathCompletionState())
    }
}
