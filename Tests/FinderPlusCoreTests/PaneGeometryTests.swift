import Foundation
import Testing
@testable import FinderPlusCore

@Suite("PaneGeometry")
struct PaneGeometryTests {
    typealias F = PaneFixture

    @Test func lengthsFollowFractionsAndSumToAvailable() {
        let lengths = PaneGeometry.lengths(fractions: [0.25, 0.25, 0.5], available: 400)
        #expect(lengths == [100, 100, 200])
    }

    @Test func lengthsAreWholePointsWithLastTakingRemainder() {
        let lengths = PaneGeometry.lengths(fractions: [1.0 / 3, 1.0 / 3, 1.0 / 3], available: 100.5)
        #expect(lengths.dropLast().allSatisfy { $0 == $0.rounded() })
        #expect(abs(lengths.reduce(0, +) - 100.5) < 1e-9)
        #expect(lengths.allSatisfy { $0 >= 33 && $0 <= 35 })
    }

    @Test func lengthsHandleEmptyOrDegenerateInput() {
        #expect(PaneGeometry.lengths(fractions: [], available: 100).isEmpty)
        #expect(PaneGeometry.lengths(fractions: [0.5, 0.5], available: 0) == [0, 0])
        #expect(PaneGeometry.lengths(fractions: [0.5, 0.5], available: -10) == [0, 0])
        #expect(PaneGeometry.lengths(fractions: [0, 0], available: 10) == [5, 5])
    }

    @Test func fractionsComeFromLengths() {
        #expect(F.approximatelyEqual(PaneGeometry.fractions(lengths: [100, 300]), [0.25, 0.75]))
        #expect(PaneGeometry.fractions(lengths: [0, 0]) == [0.5, 0.5])
        #expect(PaneGeometry.fractions(lengths: []).isEmpty)
    }

    @Test func roundTripKeepsFractionsClose() {
        let original = [0.3, 0.45, 0.25]
        let lengths = PaneGeometry.lengths(fractions: original, available: 997)
        #expect(PaneGeometry.sameFractions(PaneGeometry.fractions(lengths: lengths), original))
    }

    @Test func sameFractionsUsesTolerance() {
        #expect(PaneGeometry.sameFractions([0.5, 0.5], [0.5004, 0.4996]))
        #expect(!PaneGeometry.sameFractions([0.5, 0.5], [0.52, 0.48]))
        #expect(!PaneGeometry.sameFractions([0.5, 0.5], [1]))
    }

    @Test func insertionIndexCountsTabsLeftOfPoint() {
        let midpoints = [50.0, 150, 250]
        #expect(PaneGeometry.insertionIndex(at: 10, tabMidpoints: midpoints) == 0)
        #expect(PaneGeometry.insertionIndex(at: 60, tabMidpoints: midpoints) == 1)
        #expect(PaneGeometry.insertionIndex(at: 249, tabMidpoints: midpoints) == 2)
        #expect(PaneGeometry.insertionIndex(at: 900, tabMidpoints: midpoints) == 3)
        #expect(PaneGeometry.insertionIndex(at: 0, tabMidpoints: []) == 0)
    }
}
