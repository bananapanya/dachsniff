import Testing
@testable import FinderPlusCore

@Suite struct GridNavigatorTests {
    private func at(_ section: Int, _ item: Int) -> GridPosition {
        GridPosition(section: section, item: item)
    }

    @Test func startsAtFirstItemOfFirstNonEmptySection() {
        let navigator = GridNavigator(sectionCounts: [0, 3], columns: 4)
        #expect(navigator.move(from: nil, .down) == at(1, 0))
        #expect(navigator.move(from: at(5, 0), .left) == at(1, 0))
        #expect(GridNavigator(sectionCounts: [], columns: 4).move(from: nil, .right) == nil)
    }

    @Test func leftAndRightFollowDisplayOrderAcrossRowsAndSections() {
        let navigator = GridNavigator(sectionCounts: [5, 0, 2], columns: 4)
        #expect(navigator.move(from: at(0, 3), .right) == at(0, 4))
        #expect(navigator.move(from: at(0, 4), .right) == at(2, 0))
        #expect(navigator.move(from: at(2, 0), .left) == at(0, 4))
        #expect(navigator.move(from: at(2, 1), .right) == at(2, 1))
        #expect(navigator.move(from: at(0, 0), .left) == at(0, 0))
    }

    @Test func upAndDownKeepTheColumn() {
        let navigator = GridNavigator(sectionCounts: [10], columns: 4)
        #expect(navigator.move(from: at(0, 1), .down) == at(0, 5))
        #expect(navigator.move(from: at(0, 5), .up) == at(0, 1))
        // 아랫줄(8, 9)이 짧으면 그 줄의 마지막 항목으로.
        #expect(navigator.move(from: at(0, 7), .down) == at(0, 9))
        #expect(navigator.move(from: at(0, 9), .down) == at(0, 9))
        #expect(navigator.move(from: at(0, 2), .up) == at(0, 2))
    }

    @Test func upAndDownCrossSections() {
        let navigator = GridNavigator(sectionCounts: [6, 0, 3], columns: 4)
        // 첫 구간의 마지막 줄(4, 5)에서 아래 → 다음 구간 첫 줄 같은 열.
        #expect(navigator.move(from: at(0, 5), .down) == at(2, 1))
        // 열이 모자라면 그 줄의 끝.
        let short = GridNavigator(sectionCounts: [8, 2], columns: 4)
        #expect(short.move(from: at(0, 7), .down) == at(1, 1))
        // 위로 가면 이전 구간 마지막 줄의 같은 열, 없으면 그 줄의 끝.
        #expect(navigator.move(from: at(2, 0), .up) == at(0, 4))
        #expect(navigator.move(from: at(2, 2), .up) == at(0, 5))
    }

    @Test func singleColumnIsAtLeastOne() {
        let navigator = GridNavigator(sectionCounts: [3], columns: 0)
        #expect(navigator.columns == 1)
        #expect(navigator.move(from: at(0, 0), .down) == at(0, 1))
    }
}
