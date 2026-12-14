import Foundation

extension ColumnLayout {
    /// 저장한 너비와 별도로, 지금 칸에서 표시할 너비를 열 순서대로 돌려준다.
    /// 좁으면 앞쪽 열을 온전히 보여 주고 나머지는 가로 스크롤로 볼 수 있게 둔다.
    public func fittedWidths(viewport: Double, inset: Double, spacing: Double) -> [Double] {
        let preferred = entries.map(\.width)
        guard viewport.isFinite, viewport > 0 else { return preferred }
        let compact = entries.map { min($0.width, $0.column.compactWidth) }
        var count = entries.count
        // 마지막 열까지 들어올 때만 표 오른쪽 여백이 필요하다.
        func room() -> Double {
            floor(viewport - (count == entries.count ? 2 : 1) * inset - Double(count) * spacing)
        }
        while count > 1, compact.prefix(count).reduce(0, +) > room() { count -= 1 }
        let available = max(ListColumn.name.minWidth, room())
        let total = preferred.prefix(count).reduce(0, +)
        var result = preferred
        if total <= available {
            // 이름 너비를 직접 지정했으면 큰 창에서도 그 값을 우선한다.
            if preferred[0] == ListColumn.name.defaultWidth { result[0] += available - total }
            return result
        }
        if count == 1 {
            result[0] = available
            return result
        }
        // 읽을 수 있는 너비를 먼저 확보한 뒤 원래 너비까지 남은 차이에 비례해 늘린다.
        let minimum = compact.prefix(count).reduce(0, +)
        let proportion = (available - minimum) / (total - minimum)
        for index in 1..<count {
            result[index] = compact[index] + floor((preferred[index] - compact[index]) * proportion)
        }
        result[0] = available - result[1..<count].reduce(0, +)
        return result
    }
}

private extension ListColumn {
    var compactWidth: Double {
        switch self {
        case .name: return 172
        case .modified, .created: return 96
        case .size: return 84
        case .kind: return 100
        }
    }
}
