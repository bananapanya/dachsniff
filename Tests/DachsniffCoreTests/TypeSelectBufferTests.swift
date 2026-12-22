import Testing
import Foundation
@testable import DachsniffCore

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

    @Test func matchesUncomposedKeystrokes() {
        let names = ["사진", "값.txt", "과제", "한글".decomposedStringWithCanonicalMapping, "문서"]
        #expect(TypeSelectBuffer.bestMatch(for: "ㅎ", in: names) == 3)
        #expect(TypeSelectBuffer.bestMatch(for: "ㅎㅏㄴ", in: names) == 3)
        #expect(TypeSelectBuffer.bestMatch(for: "ㄱㅏㅂㅅ", in: names) == 1)
        #expect(TypeSelectBuffer.bestMatch(for: "ㄱㅗㅏ", in: names) == 2)
        // "문"까지 친 뒤 받침이 다음 글자의 첫소리로 넘어가는 중간 상태도 맞는다.
        #expect(TypeSelectBuffer.bestMatch(for: "ㅁㅜㄴㅅ", in: names) == 4)
        // 맞는 이름이 없으면 이름순으로 바로 뒤.
        #expect(TypeSelectBuffer.bestMatch(for: "ㅂ", in: names) == 0)
    }

    @Test func nextMatchStaysInTheGivenRowsAndWraps() {
        let names = [nil, "report", "가나다", "한글", nil, "Readme", "하늘"]
        func next(_ query: String, from start: Int, to end: Int) -> Int? {
            TypeSelectBuffer.nextMatch(for: query, from: start, to: end, count: names.count) { names[$0] }
        }
        #expect(next("re", from: 0, to: 0) == 1)
        #expect(next("re", from: 2, to: 2) == 5)
        #expect(next("re", from: 6, to: 6) == 1)
        #expect(next("re", from: 2, to: 5) == nil)
        #expect(next("ㅎㅏㄴ", from: 0, to: 0) == 3)
        #expect(next("ㅎㅏㄴ", from: 4, to: 4) == 6)
        #expect(next("ㅎㅏㄴㅡ", from: 0, to: 0) == 6)
        #expect(next("한", from: 0, to: 0) == 3)
        #expect(next("ㅂ", from: 0, to: 0) == nil)
        #expect(next("", from: 0, to: 0) == nil)
        #expect(TypeSelectBuffer.nextMatch(for: "a", from: 0, to: 0, count: 0) { _ in "a" } == nil)
    }

    @Test func withoutPrefixMatchPicksNextNameAlphabetically() {
        let names = ["delta", "alpha", "charlie", "echo"]
        #expect(TypeSelectBuffer.bestMatch(for: "b", in: names) == 2)
        #expect(TypeSelectBuffer.bestMatch(for: "dz", in: names) == 3)
        #expect(TypeSelectBuffer.bestMatch(for: "zz", in: names) == nil)
    }
}
