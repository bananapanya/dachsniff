import Foundation

/// 태그가 생기기 전부터 쓰던 색 레이블. `com.apple.FinderInfo`의 9번째 바이트 1~3번 비트에 색 번호로 들어 있다.
///
/// 시스템은 태그를 바꿀 때 마지막 색 태그의 색을 여기에도 쓴다. 태그만 지우고 레이블을 남기면
/// Finder와 다른 앱에는 색이 계속 보인다.
enum FinderLabel {
    private static let size = 32
    private static let flagsByte = 9
    private static let mask: UInt8 = 0b0000_1110

    /// 레이블 색. 없거나 읽을 수 없으면 nil.
    static func color(of url: URL) -> TagColor? {
        guard let info = ExtendedAttributes.read(ExtendedAttributes.finderInfo, at: url), info.count > flagsByte,
              let color = TagColor(labelNumber: Int((info[flagsByte] & mask) >> 1)), color != .none else { return nil }
        return color
    }

    /// 레이블 색만 바꾸고 나머지 정보는 그대로 둔다.
    static func setColor(_ color: TagColor, of url: URL) throws {
        let stored = try ExtendedAttributes.value(ExtendedAttributes.finderInfo, at: url)
        var info = stored ?? Data(count: size)
        guard info.count == size else { return }
        let updated = (info[flagsByte] & ~mask) | UInt8(color.labelNumber) << 1
        guard updated != info[flagsByte] else { return }
        info[flagsByte] = updated
        try ExtendedAttributes.write(info, name: ExtendedAttributes.finderInfo, at: url)
    }
}
