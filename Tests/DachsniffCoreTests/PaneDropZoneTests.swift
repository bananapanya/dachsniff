import Foundation
import Testing
@testable import DachsniffCore

@Suite("PaneDropZone")
struct PaneDropZoneTests {
    private func zone(_ x: Double, _ y: Double, _ width: Double = 400, _ height: Double = 300) -> PaneDropZone {
        PaneDropZone.zone(x: x, y: y, width: width, height: height)
    }

    @Test func outerBandPicksNearestEdge() {
        #expect(zone(10, 150) == .left)
        #expect(zone(390, 150) == .right)
        #expect(zone(200, 10) == .top)
        #expect(zone(200, 290) == .bottom)
    }

    @Test func insideBandIsCenter() {
        #expect(zone(200, 150) == .center)
        // 띠의 경계(28%) 바로 안쪽과 바깥쪽.
        #expect(zone(400 * 0.27, 150) == .left)
        #expect(zone(400 * 0.29, 150) == .center)
        #expect(zone(200, 300 * 0.71) == .center)
        #expect(zone(200, 300 * 0.75) == .bottom)
    }

    @Test func cornerUsesRelativeDistance() {
        // 왼쪽 위 모서리 근처: 너비 대비(5%)가 높이 대비(10%)보다 가깝다.
        #expect(zone(20, 30) == .left)
        // 높이 대비가 더 가깝다.
        #expect(zone(60, 6) == .top)
    }

    @Test func tieBreaksInFixedOrder() {
        // 정사각형 왼쪽 위 대각선: 왼쪽이 위보다 먼저.
        #expect(zone(10, 10, 100, 100) == .left)
        #expect(zone(90, 90, 100, 100) == .right)
    }

    @Test func pointsOutsideAreClampedToEdges() {
        #expect(zone(-50, 150) == .left)
        #expect(zone(200, 400) == .bottom)
    }

    @Test func degenerateSizeIsCenter() {
        #expect(zone(0, 0, 0, 300) == .center)
        #expect(zone(10, 10, 400, -1) == .center)
        #expect(zone(.nan, 10) == .center)
    }

    @Test func edgesMapToSplitAxisAndPlacement() {
        #expect(PaneDropZone.center.split == nil)
        #expect(PaneDropZone.left.split?.axis == .sideBySide)
        #expect(PaneDropZone.left.split?.placement == .before)
        #expect(PaneDropZone.right.split?.axis == .sideBySide)
        #expect(PaneDropZone.right.split?.placement == .after)
        #expect(PaneDropZone.top.split?.axis == .stacked)
        #expect(PaneDropZone.top.split?.placement == .before)
        #expect(PaneDropZone.bottom.split?.axis == .stacked)
        #expect(PaneDropZone.bottom.split?.placement == .after)
    }

    @Test func highlightCoversHalfOrWhole() {
        #expect(PaneDropZone.center.highlight(width: 400, height: 300) == PaneRect(x: 0, y: 0, width: 400, height: 300))
        #expect(PaneDropZone.left.highlight(width: 400, height: 300) == PaneRect(x: 0, y: 0, width: 200, height: 300))
        #expect(PaneDropZone.right.highlight(width: 400, height: 300) == PaneRect(x: 200, y: 0, width: 200, height: 300))
        #expect(PaneDropZone.top.highlight(width: 400, height: 300) == PaneRect(x: 0, y: 0, width: 400, height: 150))
        #expect(PaneDropZone.bottom.highlight(width: 400, height: 300) == PaneRect(x: 0, y: 150, width: 400, height: 150))
    }

    @Test func highlightOfOddSizeStaysInside() {
        let right = PaneDropZone.right.highlight(width: 401, height: 301)
        #expect(right.x + right.width == 401)
        let bottom = PaneDropZone.bottom.highlight(width: 401, height: 301)
        #expect(bottom.y + bottom.height == 301)
        #expect(PaneDropZone.left.highlight(width: -5, height: 10).width == 0)
    }
}
