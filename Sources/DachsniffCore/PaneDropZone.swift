import Foundation

/// 탭을 칸의 내용 영역(탭 막대 아래)에 끌어 놓을 자리. 가장자리면 그쪽에 새 칸을 만들어 탭을 옮기고,
/// 가운데면 그 칸으로 탭을 옮긴다(VS Code와 같다).
public enum PaneDropZone: String, CaseIterable, Equatable, Sendable {
    case center
    case left
    case right
    case top
    case bottom

    /// 가장자리 띠의 두께. 칸 너비(왼쪽·오른쪽)나 높이(위·아래)에 대한 비율이다.
    public static let edgeFraction = 0.28

    /// 내용 영역 안의 점이 가리키는 자리. 좌표는 왼쪽 위가 원점이고 아래로 y가 커진다.
    ///
    /// 네 가장자리까지의 거리를 각 방향 길이에 대한 비율로 재어 가장 가까운 가장자리를 고른다.
    /// 그 비율이 `edgeFraction` 이상이면 가운데다. 같으면 왼쪽, 오른쪽, 위, 아래 순으로 고른다.
    /// 영역 밖의 점은 가장자리로 붙이고, 크기가 0 이하이면 가운데다.
    public static func zone(x: Double, y: Double, width: Double, height: Double) -> PaneDropZone {
        guard width > 0, height > 0, x.isFinite, y.isFinite else { return .center }
        let fx = min(max(x / width, 0), 1)
        let fy = min(max(y / height, 0), 1)
        let candidates: [(zone: PaneDropZone, distance: Double)] = [
            (.left, fx), (.right, 1 - fx), (.top, fy), (.bottom, 1 - fy),
        ]
        var best = candidates[0]
        for candidate in candidates.dropFirst() where candidate.distance < best.distance {
            best = candidate
        }
        return best.distance < edgeFraction ? best.zone : .center
    }

    /// 가장자리면 새 칸을 만들 분할 방향과, 새 칸을 원래 칸의 앞·뒤 어디에 둘지. 가운데면 nil.
    public var split: (axis: SplitAxis, placement: PanePlacement)? {
        switch self {
        case .center: return nil
        case .left: return (.sideBySide, .before)
        case .right: return (.sideBySide, .after)
        case .top: return (.stacked, .before)
        case .bottom: return (.stacked, .after)
        }
    }

    /// 놓을 자리 표시가 덮을 사각형(왼쪽 위 원점). 가장자리면 그쪽 절반, 가운데면 전체.
    public func highlight(width: Double, height: Double) -> PaneRect {
        let w = max(width, 0)
        let h = max(height, 0)
        let halfW = (w / 2).rounded()
        let halfH = (h / 2).rounded()
        switch self {
        case .center: return PaneRect(x: 0, y: 0, width: w, height: h)
        case .left: return PaneRect(x: 0, y: 0, width: halfW, height: h)
        case .right: return PaneRect(x: w - halfW, y: 0, width: halfW, height: h)
        case .top: return PaneRect(x: 0, y: 0, width: w, height: halfH)
        case .bottom: return PaneRect(x: 0, y: h - halfH, width: w, height: halfH)
        }
    }
}

/// AppKit 없이 쓰는 사각형(포인트). 원점이 어느 모서리인지는 만드는 쪽이 정한다.
public struct PaneRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}
