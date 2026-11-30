import Foundation

/// 격자 안에서 화살표로 옮겨 갈 방향.
public enum GridDirection {
    case up, down, left, right
}

/// 구간(섹션)으로 나뉜 격자에서의 위치.
public struct GridPosition: Hashable {
    public let section: Int
    public let item: Int

    public init(section: Int, item: Int) {
        self.section = section
        self.item = item
    }
}

/// 구간별로 줄을 바꿔 놓은 격자(아이콘 보기)에서 화살표 키의 목적지를 계산한다.
///
/// - 왼쪽/오른쪽은 표시 순서의 앞/뒤 항목이다(줄 끝과 구간 경계를 넘어간다).
/// - 위/아래는 같은 열의 윗줄/아랫줄이다. 아랫줄이 짧으면 그 줄의 마지막 항목으로,
///   구간의 첫/마지막 줄이면 이웃 구간의 마지막/첫 줄 같은 열(없으면 그 줄의 끝)로 간다.
/// - 더 갈 곳이 없으면 제자리를 돌려준다. 현재 위치가 없거나 범위 밖이면 첫 항목을 돌려준다.
public struct GridNavigator {
    public let sectionCounts: [Int]
    public let columns: Int

    public init(sectionCounts: [Int], columns: Int) {
        self.sectionCounts = sectionCounts
        self.columns = max(columns, 1)
    }

    public var first: GridPosition? {
        sectionCounts.firstIndex { $0 > 0 }.map { GridPosition(section: $0, item: 0) }
    }

    public func move(from current: GridPosition?, _ direction: GridDirection) -> GridPosition? {
        guard let current, isValid(current) else { return first }
        switch direction {
        case .left: return previous(current) ?? current
        case .right: return next(current) ?? current
        case .up: return above(current) ?? current
        case .down: return below(current) ?? current
        }
    }

    private func isValid(_ position: GridPosition) -> Bool {
        sectionCounts.indices.contains(position.section)
            && (0..<sectionCounts[position.section]).contains(position.item)
    }

    private func previous(_ position: GridPosition) -> GridPosition? {
        if position.item > 0 { return GridPosition(section: position.section, item: position.item - 1) }
        guard let section = neighborSection(of: position.section, step: -1) else { return nil }
        return GridPosition(section: section, item: sectionCounts[section] - 1)
    }

    private func next(_ position: GridPosition) -> GridPosition? {
        if position.item + 1 < sectionCounts[position.section] {
            return GridPosition(section: position.section, item: position.item + 1)
        }
        return neighborSection(of: position.section, step: 1).map { GridPosition(section: $0, item: 0) }
    }

    private func above(_ position: GridPosition) -> GridPosition? {
        if position.item >= columns {
            return GridPosition(section: position.section, item: position.item - columns)
        }
        guard let section = neighborSection(of: position.section, step: -1) else { return nil }
        let count = sectionCounts[section]
        let lastRowStart = (count - 1) / columns * columns
        return GridPosition(section: section, item: min(lastRowStart + position.item % columns, count - 1))
    }

    private func below(_ position: GridPosition) -> GridPosition? {
        let count = sectionCounts[position.section]
        let row = position.item / columns
        let lastRow = (count - 1) / columns
        if row < lastRow {
            return GridPosition(section: position.section, item: min(position.item + columns, count - 1))
        }
        guard let section = neighborSection(of: position.section, step: 1) else { return nil }
        return GridPosition(section: section, item: min(position.item % columns, sectionCounts[section] - 1))
    }

    /// 비어 있지 않은 이웃 구간.
    private func neighborSection(of section: Int, step: Int) -> Int? {
        var candidate = section + step
        while sectionCounts.indices.contains(candidate) {
            if sectionCounts[candidate] > 0 { return candidate }
            candidate += step
        }
        return nil
    }
}
