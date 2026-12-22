import Testing
import CoreGraphics
@testable import DachsniffCore

@Suite struct ColumnAutoWidthTests {
    private func width(needed: CGFloat, base: CGFloat = 230, room: CGFloat = 0) -> CGFloat {
        ColumnAutoWidth.width(needed: needed, base: base, room: room, minimumWidth: 120, maximumWidth: 640)
    }

    @Test func shortNamesKeepBaseWidth() {
        #expect(width(needed: 150, room: 800) == 230)
    }

    @Test func longNamesGrowToComfortableWidthWithoutRoom() {
        #expect(width(needed: 300) == 300)
        #expect(width(needed: 500) == ColumnAutoWidth.comfortableWidth)
    }

    @Test func leftoverRoomLetsColumnGrowFurther() {
        #expect(width(needed: 500, room: 600) == 500)
        #expect(width(needed: 500, room: 450) == 450)
    }

    @Test func neverExceedsMaximum() {
        #expect(width(needed: 2000, room: 2000) == 640)
    }

    @Test func userWiderBaseIsKept() {
        #expect(width(needed: 100, base: 420) == 420)
        #expect(width(needed: 600, base: 420) == 420)
    }

    @Test func widestCandidatesKeepTheWidestNames() {
        let short = (0..<500).map { "file\($0).txt" }
        let wide = ["아주 긴 한글 이름의 문서 파일입니다.txt", "WWWWWWWWWWWWWWWWWWWWWW.txt", "아주 긴 풀어쓴 이름의 문서.txt".decomposedStringWithCanonicalMapping]
        let picked = ColumnAutoWidth.widestCandidates(short + wide, limit: 8)
        #expect(picked.count == 8)
        #expect(Set(wide).isSubset(of: Set(picked)))
        #expect(ColumnAutoWidth.widestCandidates(wide, limit: 8) == wide)
    }
}
