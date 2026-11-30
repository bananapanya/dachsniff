import AppKit

/// 아이콘 칸 하나의 치수. 아이콘 크기와 글자 크기에서 나머지를 계산한다.
///
/// 칸 = 위 여백 + 아이콘 상자(아이콘 + 상자 여백) + 간격 + 이름(최대 `labelLines`줄) + 아래 여백.
struct FileIconStyle: Equatable {
    let iconSize: CGFloat
    let textSize: CGFloat
    /// 이름 줄 수. 0이면 이름을 그리지 않는다(갤러리의 필름 띠).
    let labelLines: Int

    static func icon(size: Double, textSize: Int) -> FileIconStyle {
        FileIconStyle(iconSize: CGFloat(size.rounded()), textSize: CGFloat(textSize), labelLines: 2)
    }

    static func thumbnail(size: CGFloat) -> FileIconStyle {
        FileIconStyle(iconSize: size, textSize: CGFloat(NSFont.systemFontSize), labelLines: 0)
    }

    static let topMargin: CGFloat = 3
    static let labelGap: CGFloat = 3
    /// 이름 배경(선택 시)의 안쪽 여백.
    static let labelPadding = NSSize(width: 4, height: 1)

    var font: NSFont { .systemFont(ofSize: textSize) }

    var lineHeight: CGFloat {
        let font = self.font
        return ceil(font.ascender - font.descender + font.leading)
    }

    /// 아이콘 둘레 선택 상자의 여백.
    var boxPadding: CGFloat { max(3, (iconSize * 0.07).rounded()) }

    var boxSide: CGFloat { iconSize + boxPadding * 2 }

    /// 이름 줄 하나의 최대 폭(배경 여백 제외).
    var labelTextWidth: CGFloat {
        guard labelLines > 0 else { return 0 }
        // 작은 아이콘에서도 이름이 너무 좁지 않게, 글자 크기에 비례한 최소 폭을 둔다.
        return max(boxSide + 4, (textSize * 8).rounded())
    }

    var itemSize: NSSize {
        guard labelLines > 0 else { return NSSize(width: boxSide + 4, height: boxSide + 4) }
        let width = labelTextWidth + Self.labelPadding.width * 2 + 4
        let labelHeight = lineHeight * CGFloat(labelLines) + Self.labelPadding.height * 2
        return NSSize(width: width, height: Self.topMargin + boxSide + Self.labelGap + labelHeight + 3)
    }

    /// 칸 안(위가 0인 좌표)에서 아이콘 상자의 위치.
    func boxFrame(in bounds: NSRect) -> NSRect {
        let top = labelLines > 0 ? Self.topMargin : (bounds.height - boxSide) / 2
        return NSRect(x: ((bounds.width - boxSide) / 2).rounded(), y: top.rounded(), width: boxSide, height: boxSide)
    }

    /// 칸 안에서 이름 줄들이 차지하는 위치(배경 여백 포함). `widths`는 줄마다의 글자 폭.
    func labelFrame(in bounds: NSRect, lineWidths widths: [CGFloat]) -> NSRect {
        guard !widths.isEmpty else { return .zero }
        let textWidth = min(widths.max() ?? 0, labelTextWidth)
        let width = ceil(textWidth) + Self.labelPadding.width * 2
        let height = lineHeight * CGFloat(widths.count) + Self.labelPadding.height * 2
        let top = boxFrame(in: bounds).maxY + Self.labelGap
        return NSRect(x: ((bounds.width - width) / 2).rounded(), y: top, width: width, height: height)
    }
}
