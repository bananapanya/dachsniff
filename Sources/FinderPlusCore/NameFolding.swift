import Foundation

/// 검색용 이름 접기. 대소문자·발음 구별 기호·전각/반각을 무시하고 NFC로 맞춘 UTF-8 바이트를 만든다.
///
/// 디스크의 이름은 NFD(한글 자모가 풀린 형태)일 수 있고 입력한 검색어는 보통 NFC다.
/// 이름과 검색어를 같은 함수로 접으므로 둘 다 같은 바이트 열이 되어 바이트 단위 부분 일치로 비교할 수 있다.
/// 한글 음절 중간(초성만 등)은 일치하지 않는다: "하"는 "한"과 다른 음절이다.
enum NameFolding {
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// 검색어나 이름 하나를 접는다.
    static func fold(_ string: String) -> [UInt8] {
        var utf8 = Array(string.utf8)
        if utf8.allSatisfy({ $0 < 0x80 }) {
            for index in utf8.indices where isUpperASCII(utf8[index]) {
                utf8[index] |= 0x20
            }
            return utf8
        }
        return Array(foldUnicode(string).utf8)
    }

    /// `name`을 접은 결과를 `output` 끝에 붙인다. 접은 결과가 원래 바이트와 같으면 아무것도 붙이지 않고
    /// false를 돌려준다(저장 공간을 아끼려고 원래 이름을 같이 쓴다).
    static func appendFolded(_ name: UnsafeBufferPointer<UInt8>, to output: inout [UInt8]) -> Bool {
        var hasUpper = false
        for byte in name {
            if byte >= 0x80 {
                return appendFoldedUnicode(name, to: &output)
            }
            if isUpperASCII(byte) { hasUpper = true }
        }
        guard hasUpper else { return false }
        for byte in name {
            output.append(isUpperASCII(byte) ? byte | 0x20 : byte)
        }
        return true
    }

    /// 확장자(마지막 `.` 뒤)를 접은 바이트. 검색 조건의 확장자와 비교한다.
    static func foldExtension(_ ext: String) -> [UInt8] {
        var trimmed = Substring(ext)
        while trimmed.hasPrefix(".") { trimmed = trimmed.dropFirst() }
        return fold(String(trimmed))
    }

    private static func appendFoldedUnicode(_ name: UnsafeBufferPointer<UInt8>, to output: inout [UInt8]) -> Bool {
        let folded = foldUnicode(String(decoding: name, as: UTF8.self))
        var same = folded.utf8.count == name.count
        if same {
            var index = 0
            for byte in folded.utf8 {
                if byte != name[index] {
                    same = false
                    break
                }
                index += 1
            }
        }
        guard !same else { return false }
        output.append(contentsOf: folded.utf8)
        return true
    }

    private static func foldUnicode(_ string: String) -> String {
        string.folding(options: options, locale: nil).precomposedStringWithCanonicalMapping
    }

    @inline(__always)
    private static func isUpperASCII(_ byte: UInt8) -> Bool {
        byte >= 0x41 && byte <= 0x5A
    }
}
