import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct TypeSelectBufferTests {
    @Test func accumulatesWithinTimeoutAndRestartsAfter() {
        var buffer = TypeSelectBuffer(timeout: 1)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(buffer.append("r", at: start) == "r")
        #expect(buffer.append("e", at: start.addingTimeInterval(0.5)) == "re")
        #expect(buffer.append("x", at: start.addingTimeInterval(2)) == "x")
        buffer.reset()
        #expect(buffer.query.isEmpty)
    }

    @Test func picksFirstPrefixMatchInDisplayOrder() {
        let names = ["Zeta", "readme.md", "Report.pdf", "café"]
        #expect(TypeSelectBuffer.bestMatch(for: "re", in: names) == 1)
        #expect(TypeSelectBuffer.bestMatch(for: "REP", in: names) == 2)
        #expect(TypeSelectBuffer.bestMatch(for: "cafe", in: names) == 3)
        #expect(TypeSelectBuffer.bestMatch(for: "", in: names) == nil)
    }

    @Test func matchesKoreanNames() {
        let names = ["사진", "문서", "문서 보관함"]
        #expect(TypeSelectBuffer.bestMatch(for: "문서", in: names) == 1)
        #expect(TypeSelectBuffer.bestMatch(for: "사", in: names) == 0)
    }

    @Test func withoutPrefixMatchPicksNextNameAlphabetically() {
        let names = ["delta", "alpha", "charlie", "echo"]
        #expect(TypeSelectBuffer.bestMatch(for: "b", in: names) == 2)
        #expect(TypeSelectBuffer.bestMatch(for: "dz", in: names) == 3)
        #expect(TypeSelectBuffer.bestMatch(for: "zz", in: names) == nil)
    }
}
