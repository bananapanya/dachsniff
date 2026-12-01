import CoreGraphics

/// 컬럼 보기에서 폴더를 처음 읽었을 때 컬럼 너비를 내용에 맞추는 규칙.
///
/// - 기본 너비보다 좁히지 않는다(짧은 이름만 있는 폴더는 기본 너비 그대로).
/// - 이름이 길면 `comfortableWidth`까지 넓힌다.
/// - 화면에 남는 자리(`room`)가 더 있으면, 가로 스크롤이 생기지 않는 한 그만큼 더 넓힌다.
/// - 어떤 경우에도 `maximumWidth`를 넘지 않는다.
public enum ColumnAutoWidth {
    /// 남는 자리가 없어도 이름을 보이려고 넓히는 한도.
    public static let comfortableWidth: CGFloat = 360

    /// - Parameters:
    ///   - needed: 가장 긴 이름이 잘리지 않는 너비(여백 포함).
    ///   - base: 새 컬럼의 기본 너비.
    ///   - room: 다른 컬럼을 뺀, 이 컬럼이 가로 스크롤 없이 쓸 수 있는 너비.
    ///   - minimumWidth: 컬럼 너비의 하한.
    ///   - maximumWidth: 컬럼 너비의 상한.
    public static func width(needed: CGFloat, base: CGFloat, room: CGFloat,
                             minimumWidth: CGFloat, maximumWidth: CGFloat) -> CGFloat {
        let upper = min(max(comfortableWidth, room, base), maximumWidth)
        let width = min(max(needed, base), upper)
        return min(max(width, minimumWidth), maximumWidth)
    }
}
