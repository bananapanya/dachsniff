import Testing
import CoreText
@testable import FinderPlusCore

@Suite struct NameLineBreakerTests {
    private let font = CTFontCreateUIFontForLanguage(.system, 12, nil)!

    private func lines(_ text: String, width: CGFloat = 90) -> [String] {
        NameLineBreaker.lines(for: text, font: font, width: width)
    }

    @Test func shortNameIsOneLine() {
        #expect(lines("a.txt") == ["a.txt"])
        #expect(lines("") == [])
    }

    @Test func longNameWrapsWithoutTruncationWhenItFits() {
        let result = lines("Quarterly report final.pdf")
        #expect(result.count == 2)
        #expect(result.joined(separator: " ") == "Quarterly report final.pdf")
        #expect(!result.joined().contains(NameLineBreaker.ellipsis))
    }

    @Test func overflowingNameTruncatesTheLastLineInTheMiddle() {
        let name = "an extremely long file name that will never fit in two lines at all - version 12.jpeg"
        let result = lines(name)
        #expect(result.count == 2)
        #expect(name.hasPrefix(result[0]))
        #expect(result[1].contains(NameLineBreaker.ellipsis))
        #expect(result[1].hasSuffix(".jpeg"))
        for line in result {
            #expect(NameLineBreaker.width(of: line, font: font) <= 90)
        }
    }

    @Test func nameWithoutSpacesBreaksInsideTheWord() {
        let name = String(repeating: "x", count: 80) + ".png"
        let result = lines(name)
        #expect(result.count == 2)
        #expect(result[1].hasSuffix(".png"))
        #expect(result.allSatisfy { NameLineBreaker.width(of: $0, font: font) <= 90 })
    }

    @Test func koreanNamesKeepWholeSyllables() {
        let name = "아주 긴 한국어 파일 이름은 두 줄에 다 들어가지 않으면 가운데가 생략됩니다.txt"
        let result = lines(name)
        #expect(result.count == 2)
        #expect(name.hasPrefix(result[0]))
        #expect(result[1].hasSuffix(".txt"))
        // 생략 앞뒤 글자가 원래 이름의 글자여야 한다(음절이 쪼개지지 않음).
        let parts = result[1].components(separatedBy: NameLineBreaker.ellipsis)
        #expect(parts.count == 2)
        #expect(name.contains(parts[0]) && name.hasSuffix(parts[1]))
    }

    @Test func singleLineLimitTruncatesTheOnlyLine() {
        let result = NameLineBreaker.lines(for: "a fairly long name.txt", font: font, width: 60, maxLines: 1)
        #expect(result.count == 1)
        #expect(result[0].contains(NameLineBreaker.ellipsis))
    }
}
