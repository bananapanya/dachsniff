import Foundation
import Testing
@testable import FinderPlusCore

@Suite("분할 비율")
struct PaneFractionsTests {
    typealias F = PaneFixture

    /// 자식 3개짜리 sideBySide 분할과 그 id.
    private func threeWay() throws -> (PaneLayout, UUID) {
        var layout = PaneLayout(url: F.a)
        let a = layout.activePaneID
        let b = try layout.requireSplit(a, axis: .sideBySide, url: F.b)
        _ = try layout.requireSplit(b, axis: .sideBySide, url: F.c)
        return (layout, layout.root.id)
    }

    @Test func setFractionsNormalizesToOne() throws {
        var (layout, splitID) = try threeWay()

        #expect(layout.setFractions([2, 1, 1], forSplit: splitID) == true)

        #expect(F.approximatelyEqual(try #require(layout.split(id: splitID)).fractions, [0.5, 0.25, 0.25]))
    }

    @Test func setFractionsClampsToMinimum() throws {
        var (layout, splitID) = try threeWay()

        #expect(layout.setFractions([1, 0, 0], forSplit: splitID) == true)

        let fractions = try #require(layout.split(id: splitID)).fractions
        let minimum = PaneSplit.minimumFraction
        #expect(F.approximatelyEqual(fractions, [1 - 2 * minimum, minimum, minimum]))
    }

    @Test func clampingTakesFromOthersProportionally() {
        let result = PaneFractions.normalized([0.01, 0.59, 0.4], count: 3, minimum: 0.05)

        // 0.04 모자란 만큼을 0.59 : 0.4 비율로 덜어 낸다.
        #expect(F.approximatelyEqual(result, [0.05, 0.59 / 0.99 * 0.95, 0.4 / 0.99 * 0.95]))
        #expect(F.sumsToOne(result))
    }

    @Test func invalidValuesCountAsZero() {
        let result = PaneFractions.normalized([.nan, -1, 3, .infinity], count: 4, minimum: 0)

        #expect(result == [0, 0, 1, 0])
    }

    @Test func allZeroBecomesEqual() {
        #expect(PaneFractions.normalized([0, 0], count: 2) == [0.5, 0.5])
    }

    @Test func countMismatchBecomesEqual() {
        #expect(F.approximatelyEqual(PaneFractions.normalized([1, 2], count: 3), [1.0 / 3, 1.0 / 3, 1.0 / 3]))
    }

    @Test func minimumIsLoweredWhenTooManyChildren() {
        var values = Array(repeating: 0.0, count: 25)
        values[0] = 1

        let result = PaneFractions.normalized(values, count: 25, minimum: 0.05)

        #expect(F.approximatelyEqual(result, Array(repeating: 1.0 / 25, count: 25)))
    }

    @Test func setFractionsRejectsWrongCountOrUnknownSplit() throws {
        var (layout, splitID) = try threeWay()
        let before = layout

        #expect(layout.setFractions([0.5, 0.5], forSplit: splitID) == false)
        #expect(layout.setFractions([0.5, 0.5], forSplit: UUID()) == false)
        #expect(layout.setFractions([1], forSplit: layout.activePaneID) == false)
        #expect(layout == before)
    }

    @Test func equalizeFractions() throws {
        var (layout, splitID) = try threeWay()
        #expect(layout.setFractions([0.7, 0.2, 0.1], forSplit: splitID) == true)

        #expect(layout.equalizeFractions(forSplit: splitID) == true)

        #expect(F.approximatelyEqual(try #require(layout.split(id: splitID)).fractions, [1.0 / 3, 1.0 / 3, 1.0 / 3]))
        #expect(layout.equalizeFractions(forSplit: UUID()) == false)
    }
}
