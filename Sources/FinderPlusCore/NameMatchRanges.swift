import Foundation

/// 퀵서치 결과에서 이름 중 검색어와 맞은 부분을 찾는다(강조 표시용).
///
/// 엔진과 같은 규칙을 따른다: 공백으로 나눈 낱말마다, 대소문자·발음 기호·NFC/NFD를 가리지 않는다.
public enum NameMatchRanges {
    /// 낱말마다 이름에서 처음 나타나는 범위(UTF-16 `NSRange`). 겹치거나 붙은 범위는 합쳐 앞에서부터 돌려준다.
    public static func ranges(of text: String, in name: String) -> [NSRange] {
        let nsName = name as NSString
        let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let found = text.split(whereSeparator: \.isWhitespace).compactMap { word -> NSRange? in
            let range = nsName.range(of: String(word), options: options)
            return range.location == NSNotFound ? nil : range
        }
        return merged(found)
    }

    static func merged(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                let end = max(NSMaxRange(last), NSMaxRange(range))
                result[result.count - 1] = NSRange(location: last.location, length: end - last.location)
            } else {
                result.append(range)
            }
        }
        return result
    }
}
