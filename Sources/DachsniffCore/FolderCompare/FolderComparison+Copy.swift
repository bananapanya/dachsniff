import Foundation

// MARK: - 한쪽으로 복사하기
//
// 고른 항목을 한 방향으로만 복사한다. 어느 쪽에서도 지우지 않는다.

extension FolderCompareRow {
    /// `side` 쪽으로 복사할 수 있는지.
    public func canCopy(to side: FolderCompareSide) -> Bool {
        switch status {
        case .only(let present): return present != side
        case .contentsDiffer, .datesDiffer: return true
        case .kindsDiffer: return false
        }
    }

    /// 아무것도 고르지 않고 복사할 때 함께 복사할지. 지금 있는 것이 더 최신이거나, 어느 쪽이 최신인지 또는
    /// 정말 다른지 모르는 항목은 사용자가 직접 골라야 대치한다.
    public func isCopiedByDefault(to side: FolderCompareSide) -> Bool {
        switch status {
        case .only(let present): return present != side
        case .contentsDiffer: return newerSide == side.other
        case .datesDiffer, .kindsDiffer: return false
        }
    }
}

/// 한 방향으로 복사할 항목들.
public struct FolderCopyPlan: Equatable {
    /// 놓을 쪽.
    public let side: FolderCompareSide
    public let rowIDs: [Int]
    /// 놓을 자리(`side` 쪽 폴더에서의 상대 경로).
    public let paths: [String]
    public let copies: [PlannedCopy]
    /// 지금 있는 항목을 대치하는 수.
    public let replacementCount: Int
    /// 그중 지금 있는 것이 더 최신인 수.
    public let newerReplacementCount: Int
}

extension FolderCopyPlan {
    /// 끝난 작업을 비교 결과에 반영하는 방법.
    public struct Outcome: Equatable {
        /// 통째로 복사해 이제 양쪽이 같은 줄.
        public let copiedRowIDs: Set<Int>
        /// 그 밖에도 바뀐 것이 있어 비교 결과가 맞지 않는지. 비교한 뒤 생긴 항목과 합치거나 이름을 바꿔 둘 다 남겼거나,
        /// 있던 항목만 치우고 실패한 경우다.
        public let isOutdated: Bool
    }

    public func outcome(of result: FileOperationResult) -> Outcome {
        let effects = result.record.effects
        // 합친 폴더는 새로 만든 항목이 아니다. 건너뛴 파일이 남아 있을 수 있어 복사했다고 하지 않는다.
        let created = Set(effects.compactMap { effect -> String? in
            if case .created(let url) = effect { return url.path }
            return nil
        })
        let copied = zip(rowIDs, copies).filter { created.contains($0.1.destination.path) }
        let places = Set(copied.map(\.1.destination.path))
        return Outcome(
            copiedRowIDs: Set(copied.map(\.0)),
            isOutdated: effects.contains { effect in effect.touchedItems.first.map { !places.contains($0.path) } ?? false })
    }
}

extension FolderComparison {
    /// `rows` 중 `side` 쪽으로 복사할 수 있는 항목의 계획.
    public func copyPlan(to side: FolderCompareSide, rows: [FolderCompareRow]) -> FolderCopyPlan {
        let chosen = rows.filter { $0.canCopy(to: side) }
        return FolderCopyPlan(
            side: side, rowIDs: chosen.map(\.id), paths: chosen.map { $0.paths[side] },
            copies: chosen.map { row in
                PlannedCopy(
                    source: url(of: row, on: side.other), destination: url(of: row, on: side), replacing: row.items[side]?.signature)
            },
            replacementCount: chosen.filter { $0.items[side] != nil }.count,
            newerReplacementCount: chosen.filter { $0.newerSide == side }.count)
    }
}
