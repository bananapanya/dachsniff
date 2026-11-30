import Foundation
import os

/// 동의 하나에 묶여 함께 멈추는 형제 폴더를 미룬다.
///
/// macOS의 "다른 앱의 데이터에 접근" 동의가 떠 있는 동안에는 `~/Library/Containers/*/Data`와
/// `~/Library/Group Containers/*` 수백 개가 모두 `open()`에서 멈춘다(이 기계: 745 + 158개). 하나씩 멈출 때마다
/// 작업자를 떼어 내면 스레드가 수백 개 남는다. 그래서 같은 부모(`X/*`)나 같은 모양(`X/*/Data`) 아래에서
/// `threshold`개가 멈추면 나머지 형제는 열지 않고 미뤄 둔다. 멈췄던 것 하나가 마침내 열리면(동의가 답해지면)
/// 미룬 형제를 그 스레드에서 이어서 읽는다.
///
/// 문턱이 4인 까닭: 홈 폴더 바로 아래 보호 폴더는 많아야 셋(데스크탑·다운로드·문서)이라 홈 전체를 미루지 않는다.
final class BlockedSiblingGate {
    static let threshold = 4

    private struct State {
        var counts: [String: Int] = [:]
        var deferred: [String: [IndexBuildRun.Item]] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// 형제를 묶는 열쇠: 같은 부모, 그리고 할아버지 아래 같은 이름(`X/*/Data`).
    static func keys(for path: String) -> [String] {
        guard let parent = CanonicalPath.parent(of: path) else { return [] }
        var keys = ["P:" + parent]
        if let grandparent = CanonicalPath.parent(of: parent) {
            keys.append("G:" + grandparent + "/*/" + CanonicalPath.lastComponent(of: path))
        }
        return keys
    }

    /// `path`의 열기가 멈췄다.
    func noteBlocked(_ path: String) {
        let keys = Self.keys(for: path)
        state.withLock { state in
            for key in keys { state.counts[key, default: 0] += 1 }
        }
    }

    /// 형제가 충분히 멈춰 있으면 이 폴더를 미루고 true. 아무것도 멈추지 않았으면 바로 false(빠른 길).
    func deferIfSuspect(_ item: IndexBuildRun.Item) -> Bool {
        state.withLock { state in
            guard !state.counts.isEmpty else { return false }
            for key in Self.keys(for: item.path) where state.counts[key, default: 0] >= Self.threshold {
                state.deferred[key, default: []].append(item)
                return true
            }
            return false
        }
    }

    /// 멈췄던 `path`가 열렸다. 같은 이유로 미뤘던 형제를 돌려주고, 이후 형제는 바로 열게 한다.
    func release(_ path: String) -> [IndexBuildRun.Item] {
        let keys = Self.keys(for: path)
        return state.withLock { state in
            var items: [IndexBuildRun.Item] = []
            for key in keys {
                state.counts[key] = nil
                items += state.deferred.removeValue(forKey: key) ?? []
            }
            return items
        }
    }
}
