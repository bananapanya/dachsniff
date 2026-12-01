import Foundation

/// 접은 이름에 어떤 글자가 들어 있는지 32비트로 줄인 것. 검색어의 글자가 하나라도 없는 이름은
/// 바이트를 비교하지 않고 건너뛴다(대부분의 이름이 여기서 걸러져 검색이 몇 배 빨라진다).
///
/// 비트: a–z는 한 글자씩(0–25), 숫자 26, `.`·`-`·`_`·공백 27, 그 밖의 ASCII 28, UTF-8 바이트(한글 등)는
/// 아래 세 비트로 29–31에 나눠 담는다. 거짓 양성(통과했지만 불일치)은 있어도 거짓 음성은 없다.
enum CharacterMask {
    @inline(__always)
    static func bit(_ byte: UInt8) -> UInt32 {
        switch byte {
        case 0x61...0x7A: return 1 << UInt32(byte - 0x61)
        case 0x30...0x39: return 1 << 26
        case 0x2E, 0x2D, 0x5F, 0x20: return 1 << 27
        case 0x80...: return 1 << (29 + UInt32(byte % 3))
        default: return 1 << 28
        }
    }

    /// 이 바이트만 쓰는 비트인지(a–z). 그렇다면 마스크 검사만으로 그 바이트가 있음을 안다.
    @inline(__always)
    static func isExact(_ byte: UInt8) -> Bool {
        byte >= 0x61 && byte <= 0x7A
    }

    static func of(_ bytes: UnsafeBufferPointer<UInt8>) -> UInt32 {
        var mask: UInt32 = 0
        for byte in bytes { mask |= bit(byte) }
        return mask
    }
}
