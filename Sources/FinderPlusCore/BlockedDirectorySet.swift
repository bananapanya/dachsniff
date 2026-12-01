import Foundation
import os

/// 읽기가 멈춰 있는 폴더들(개인정보 보호 동의를 기다리거나 파일 공급자가 응답하지 않음).
/// 빌더와 갱신기가 같이 쓴다. 갱신기는 이 아래 경로를 건드리지 않는다(건드리면 그 스레드도 멈춘다).
/// 그 폴더의 읽기가 끝나면(허용이든 거부든) 빠진다. 스레드 안전하다.
final class BlockedDirectorySet {
    private let paths = OSAllocatedUnfairLock(initialState: Set<String>())

    func insert(_ path: String) {
        paths.withLock { _ = $0.insert(path) }
    }

    func remove(_ path: String) {
        paths.withLock { _ = $0.remove(path) }
    }

    /// `path`와 그 아래의 막힌 폴더를 모두 뺀다(볼륨 루트를 떼어 낼 때).
    func removeAll(under path: String) {
        paths.withLock { set in set = set.filter { !CanonicalPath.isSameOrDescendant($0, of: path) } }
    }

    var all: [String] {
        paths.withLock { $0.sorted() }
    }

    var isEmpty: Bool {
        paths.withLock { $0.isEmpty }
    }

    /// `path`가 막힌 폴더이거나 그 아래에 있는지.
    func covers(_ path: String) -> Bool {
        paths.withLock { set in
            guard !set.isEmpty else { return false }
            return set.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
        }
    }
}
