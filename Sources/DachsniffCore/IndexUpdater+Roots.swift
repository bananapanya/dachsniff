import Foundation

// MARK: - 루트가 바뀜, 떼어 낼 수 있는 루트

extension IndexUpdater {
    /// 감시 경로가 옮겨지거나 지워졌다(`rootChanged`), 또는 볼륨이 해제됐다(`unmount`). `path` 아래에 든 루트마다
    /// 기본 루트면 전체를 다시 색인하고, 떼어 낼 수 있는 루트면 그 루트만 빼거나 다시 훑게 한다.
    func noteRootsChanged(at path: String, unmounted: Bool, roots: [String], outcome: inout Outcome) {
        let changedPath = CanonicalPath.trimmed(path)
        for root in roots where CanonicalPath.isSameOrDescendant(root, of: changedPath) {
            guard detachableRoots.contains(root) else {
                outcome.needsRebuild = true
                continue
            }
            if unmounted {
                appendOnce(root, to: &outcome.lostRoots)
                continue
            }
            // 경로 자체가 바뀌었다. 그 자리에 폴더가 아직 있으면(옮겼다 되돌림 등) 다시 훑고, 없으면 뺀다.
            // 열기가 멈추면(응답 없는 볼륨) 지금은 모르므로 그대로 둔다.
            switch diskState(root) {
            case .present(let attributes) where attributes.kind.contains(.directory):
                appendOnce(root, to: &outcome.rootsToRescan)
            case .present, .missing:
                appendOnce(root, to: &outcome.lostRoots)
            case .blocked:
                break
            }
        }
    }

    /// 기본 루트나 그 아래 큰 범위를 다시 훑으라는 알림을 묶음에서 빼고, 있었는지 돌려준다. 폴더별로 맞추면 그동안 다른 변경을
    /// 반영하지 못하므로(`/` 전체에 2분) 엔진이 병렬로 다시 색인한다(25초).
    /// FSEvents는 변경을 버리면 장치마다 하나씩 알린다. 함께 온 떼어 낼 수 있는 루트의 것도 뺀다(그때 같이 훑는다).
    func takeLargeRescans(from events: inout [FileEvent]) -> Bool {
        let roots = index.rootPaths
        let paths = Set(events.filter { !$0.flags.isDisjoint(with: .rescans) }.map { CanonicalPath.trimmed($0.path) })
        let large = paths.filter { detachableRoot(containing: $0, roots: roots) == nil && isLargeRescan($0) }
        if large.isEmpty { return false }
        let covered = large.union(detachableRoots)
        events.removeAll { !$0.flags.isDisjoint(with: .rescans) && covered.contains(CanonicalPath.trimmed($0.path)) }
        return true
    }

    /// 다시 훑을 경로를 나눈다. 떼어 낼 수 있는 루트 안의 큰 범위와, 경로 아래에 든 떼어 낼 수 있는 루트는
    /// `rootsToRescan`으로 넘긴다. 나머지는 (경로, 건너뛸 루트)로 돌려주고 호출자가 폴더별로 맞춘다.
    func planRescans(_ paths: [String], outcome: inout Outcome) -> [(String, Set<String>)] {
        var plan: [(String, Set<String>)] = []
        let roots = index.rootPaths
        for path in paths {
            if let root = detachableRoot(containing: path, roots: roots) {
                // 루트 자체의 다시 훑기는 기본 루트와 같이 큰 범위로 본다(작업 큐 밖에서 통째로 다시 훑는다).
                if path == root || isLargeRescan(path) {
                    appendOnce(root, to: &outcome.rootsToRescan)
                } else {
                    plan.append((path, []))
                }
                continue
            }
            let below = detachableRoots.filter { CanonicalPath.isSameOrDescendant($0, of: path) }
            for root in below.sorted() { appendOnce(root, to: &outcome.rootsToRescan) }
            plan.append((path, below))
        }
        return plan
    }

    /// `path`를 품은 가장 깊은 루트가 떼어 낼 수 있는 루트면 그 루트.
    func detachableRoot(containing path: String, roots: [String]) -> String? {
        var best: String?
        for root in roots where CanonicalPath.isSameOrDescendant(path, of: root) {
            if best == nil || root.utf8.count > best!.utf8.count { best = root }
        }
        guard let best, detachableRoots.contains(best) else { return nil }
        return best
    }

    private func appendOnce(_ root: String, to list: inout [String]) {
        if !list.contains(root) { list.append(root) }
    }
}
