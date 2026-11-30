import Foundation

/// 경로 자동완성 팝업에서 처리하는 키.
public enum PathCompletionKey: Equatable {
    case tab, up, down
    /// Return.
    case accept
    /// Esc.
    case cancel
}

/// 새로 계산해야 할 입력. `immediate`가 false면 입력이 멈출 때까지 기다렸다가(디바운스) 계산한다.
public struct PathCompletionQuery: Equatable {
    public let text: String
    public let immediate: Bool

    public init(text: String, immediate: Bool) {
        self.text = text
        self.immediate = immediate
    }
}

/// 상태 변화에 따라 UI가 할 일.
public struct PathCompletionResponse: Equatable {
    /// 키를 여기서 소비했는지. false면 입력 필드의 원래 처리(Return이면 이동, Esc면 편집 취소)로 넘긴다.
    public var handled: Bool
    /// 입력 필드에 넣을 문자열. 넣은 뒤 `textDidChange`를 다시 부르지 않는다(상태가 이미 반영했다).
    public var newText: String?
    public var query: PathCompletionQuery?

    public init(handled: Bool, newText: String? = nil, query: PathCompletionQuery? = nil) {
        self.handled = handled
        self.newText = newText
        self.query = query
    }

    public static let unhandled = PathCompletionResponse(handled: false)
}

/// 경로 자동완성 팝업의 상태 기계. UI와 무관하며 디렉터리를 읽지 않는다(계산은 `query`로 요청한다).
///
/// - 입력이 바뀌면 디바운스 계산을 요청한다. 새 결과가 오기 전까지는 이전 후보를 그대로 보여 준다(깜빡임 방지).
/// - 입력과 다른 문자열에 대한 결과(늦게 도착한 결과)는 버린다.
/// - 강조된 후보는 없음으로 시작한다. ↓/↑로 고른다(Return이 뜻하지 않게 후보로 이동하지 않게).
/// - Tab: 강조된 후보가 있으면 그 후보, 없으면 공통 접두사까지 채운다. 결과가 아직 없으면 즉시 계산해
///   결과가 오는 대로 채운다. Tab은 항상 소비한다(포커스가 다른 컨트롤로 넘어가지 않게).
/// - Return: 강조된 후보가 있으면 필드에 넣고, 어느 경우든 팝업을 닫고 소비하지 않는다(필드가 이동한다).
/// - Esc: 팝업이 열려 있으면 닫기만 하고 소비한다. 닫혀 있으면 소비하지 않는다(필드가 편집을 취소한다).
public struct PathCompletionState: Equatable {
    public private(set) var text = ""
    /// 마지막으로 받은 결과와 그 결과의 입력. 입력이 바뀐 뒤에도 새 결과가 올 때까지 남는다.
    public private(set) var completion: PathCompletion?
    public private(set) var completionText: String?
    public private(set) var highlightedIndex: Int?
    /// Esc로 닫은 상태. 입력이 바뀌거나 ↓를 누르면 풀린다.
    public private(set) var isDismissed = false
    private var pendingTab = false

    public init() {}

    public var candidates: [PathCompletion.Candidate] { completion?.candidates ?? [] }
    public var isOpen: Bool { !isDismissed && !candidates.isEmpty }
    /// 지금 입력에 대한 결과인지.
    public var isFresh: Bool { completionText == text && completion != nil }

    // MARK: - 입력

    /// 사용자가 입력을 바꿨을 때.
    public mutating func textDidChange(_ newText: String) -> PathCompletionQuery? {
        text = newText
        highlightedIndex = nil
        isDismissed = false
        pendingTab = false
        guard Self.isCompletable(newText) else {
            clearResults()
            return nil
        }
        return PathCompletionQuery(text: newText, immediate: false)
    }

    /// 계산 결과가 도착했을 때. 늦게 온 결과면 nil, 대기 중인 Tab이 있으면 그 결과를 돌려준다.
    public mutating func receive(_ result: PathCompletion, for queriedText: String) -> PathCompletionResponse? {
        guard queriedText == text else { return nil }
        completion = result
        completionText = queriedText
        if let index = highlightedIndex, !result.candidates.indices.contains(index) {
            highlightedIndex = nil
        }
        guard pendingTab else { return nil }
        pendingTab = false
        return completeByTab()
    }

    /// 팝업에서 후보를 클릭했을 때: 그 후보로 채우고 다음 단계를 계산한다.
    public mutating func choose(_ index: Int) -> PathCompletionResponse {
        guard candidates.indices.contains(index) else { return PathCompletionResponse(handled: true) }
        return replaceText(with: candidates[index].text)
    }

    /// 편집이 끝났을 때(포커스 잃음, 이동, 취소).
    public mutating func reset() {
        self = PathCompletionState()
    }

    // MARK: - 키

    public mutating func handle(_ key: PathCompletionKey) -> PathCompletionResponse {
        switch key {
        case .tab: return tab()
        case .down: return moveHighlight(by: 1)
        case .up: return moveHighlight(by: -1)
        case .accept: return accept()
        case .cancel: return cancel()
        }
    }

    private mutating func tab() -> PathCompletionResponse {
        guard Self.isCompletable(text) else { return PathCompletionResponse(handled: true) }
        if let index = highlightedIndex, candidates.indices.contains(index) {
            return replaceText(with: candidates[index].text)
        }
        guard isFresh else {
            pendingTab = true
            return PathCompletionResponse(handled: true, query: PathCompletionQuery(text: text, immediate: true))
        }
        return completeByTab()
    }

    private mutating func completeByTab() -> PathCompletionResponse {
        guard let completion, !completion.candidates.isEmpty else { return PathCompletionResponse(handled: true) }
        if completion.commonPrefix != text {
            return replaceText(with: completion.commonPrefix)
        }
        // 더 채울 게 없으면 닫아 둔 팝업을 다시 보여 준다(셸에서 Tab 두 번으로 목록을 보는 것과 같다).
        isDismissed = false
        return PathCompletionResponse(handled: true)
    }

    private mutating func moveHighlight(by delta: Int) -> PathCompletionResponse {
        guard !candidates.isEmpty else {
            // 닫혀 있고 결과도 없으면 ↓로 계산을 시작한다. ↑는 필드의 기본 동작(맨 앞으로)에 맡긴다.
            if delta > 0, Self.isCompletable(text), !isFresh {
                return PathCompletionResponse(handled: true, query: PathCompletionQuery(text: text, immediate: true))
            }
            return .unhandled
        }
        if isDismissed {
            guard delta > 0 else { return .unhandled }
            isDismissed = false
            highlightedIndex = 0
            return PathCompletionResponse(handled: true)
        }
        let last = candidates.count - 1
        switch (highlightedIndex, delta > 0) {
        case (nil, true): highlightedIndex = 0
        case (nil, false): highlightedIndex = last
        case (let index?, true): highlightedIndex = min(index + 1, last)
        case (let index?, false): highlightedIndex = index == 0 ? nil : index - 1
        }
        return PathCompletionResponse(handled: true)
    }

    private mutating func accept() -> PathCompletionResponse {
        let chosen = isOpen ? highlightedIndex.flatMap { candidates.indices.contains($0) ? candidates[$0].text : nil } : nil
        if let chosen {
            text = chosen
        }
        clearResults()
        isDismissed = false
        return PathCompletionResponse(handled: false, newText: chosen)
    }

    private mutating func cancel() -> PathCompletionResponse {
        guard isOpen else { return .unhandled }
        isDismissed = true
        highlightedIndex = nil
        pendingTab = false
        return PathCompletionResponse(handled: true)
    }

    // MARK: - 보조

    private mutating func replaceText(with newText: String) -> PathCompletionResponse {
        text = newText
        highlightedIndex = nil
        isDismissed = false
        pendingTab = false
        return PathCompletionResponse(handled: true, newText: newText, query: PathCompletionQuery(text: newText, immediate: true))
    }

    private mutating func clearResults() {
        completion = nil
        completionText = nil
        highlightedIndex = nil
        pendingTab = false
    }

    /// `PathCompleter`가 다룰 수 있는 입력(`/` 또는 `~`로 시작)인지.
    static func isCompletable(_ text: String) -> Bool {
        let trimmed = text.drop { $0.isWhitespace || $0.isNewline }
        return trimmed.hasPrefix("/") || trimmed.hasPrefix("~")
    }
}
