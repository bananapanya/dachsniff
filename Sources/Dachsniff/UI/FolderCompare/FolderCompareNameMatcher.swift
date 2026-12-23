import DachsniffCore
import Foundation

/// 비교 결과를 이름으로 거른다. 메인 스레드에서 쓴다.
///
/// 줄이 많으면 글자를 칠 때마다 창이 멈추지 않게 백그라운드에서 견주고, 그동안은 앞의 결과를 그대로 보인다.
/// 내용을 확인하는 동안에는 목록이 계속 바뀌므로, 한 번 견준 줄은 기억해 두고 새로 생긴 줄만 견준다.
final class FolderCompareNameMatcher {
    /// 한 낱말로 견준 결과. 줄은 같은 비교 안에서 겹치지 않는 번호로 가리킨다.
    private struct Matches {
        let text: String
        var seen: Set<Int> = []
        var matched: Set<Int> = []

        mutating func add(_ rows: [FolderCompareRow], matching found: [FolderCompareRow]) {
            seen.formUnion(rows.lazy.map(\.id))
            matched.formUnion(found.lazy.map(\.id))
        }
    }

    /// 이만큼은 바로 견준다(수십 ms).
    private let immediateLimit: Int
    /// 백그라운드에서 견준 결과가 나와 줄을 다시 보여야 할 때.
    var onChange: (() -> Void)?
    /// 찾을 낱말. 비어 있으면 모두 보인다.
    var text = ""

    /// 지금 보이는 결과. nil이면 모두 보인다.
    private var shown: Matches?
    private var generation: Int?
    private var pending: (text: String, cancellation: SearchCancellation)?

    init(immediateLimit: Int = 2_000) {
        self.immediateLimit = immediateLimit
    }

    deinit { pending?.cancellation.cancel() }

    /// 보이는 줄이 아직 `text`의 결과가 아닌지.
    var isPending: Bool { pending != nil }

    /// `rows` 중 보일 줄.
    /// - Parameter generation: 어느 비교의 줄인지(`FolderCompareSession.generation`).
    func rows(from rows: [FolderCompareRow], generation: Int) -> [FolderCompareRow] {
        let filter = FolderNameFilter(text)
        guard !filter.isEmpty else {
            cancel()
            shown = nil
            self.generation = generation
            return rows
        }
        if self.generation != generation {
            // 줄 번호가 새로 매겨졌다. 거르지 않은 새 줄이 잠깐이라도 보이지 않게 빈 결과에서 시작한다.
            cancel()
            shown = Matches(text: text)
            self.generation = generation
        }
        var next = shown.flatMap { $0.text == text ? $0 : nil } ?? Matches(text: text)
        let new = rows.filter { !next.seen.contains($0.id) }
        if new.count <= immediateLimit {
            cancel()
            next.add(new, matching: new.matching(filter))
            shown = next
        } else if pending?.text != text {
            start(new, filter, into: next)
        }
        guard let shown else { return rows }
        return rows.filter { shown.matched.contains($0.id) }
    }

    private func cancel() {
        pending?.cancellation.cancel()
        pending = nil
    }

    private func start(_ rows: [FolderCompareRow], _ filter: FolderNameFilter, into matches: Matches) {
        cancel()
        let cancellation = SearchCancellation()
        pending = (matches.text, cancellation)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var matches = matches
            for start in stride(from: 0, to: rows.count, by: 512) {
                if cancellation.isCancelled { return }
                let part = Array(rows[start..<min(start + 512, rows.count)])
                matches.add(part, matching: part.matching(filter))
            }
            DispatchQueue.main.async {
                guard let self, !cancellation.isCancelled else { return }
                self.pending = nil
                self.shown = matches
                self.onChange?()
            }
        }
    }
}
