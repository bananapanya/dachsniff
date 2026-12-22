import AppKit
import DachsniffCore

// MARK: - 컬럼 배치와 너비 조절

extension ColumnViewController {
    func layoutColumns() {
        let clip = scrollView.contentView.bounds
        var x: CGFloat = 0
        for column in columns {
            column.view.frame = NSRect(x: x, y: 0, width: column.width, height: clip.height)
            x += column.width
        }
        if let previewColumn {
            previewColumn.frame = NSRect(x: x, y: 0, width: ColumnPreviewView.defaultWidth, height: clip.height)
            x += ColumnPreviewView.defaultWidth
        }
        strip.frame = NSRect(x: 0, y: 0, width: max(x, clip.width), height: clip.height)
    }

    /// 맨 오른쪽(미리보기 또는 마지막 컬럼)이 보이게 가로로 스크롤한다.
    func revealLastColumn() {
        guard let frame = previewColumn?.frame ?? columns.last?.view.frame else { return }
        reveal(frame)
    }

    func reveal(_ frame: NSRect) {
        strip.scrollToVisible(frame)
    }

    func resize(index: Int, from startWidths: [CGFloat], by delta: CGFloat, allColumns: Bool) {
        if allColumns {
            for (offset, column) in columns.enumerated() where startWidths.indices.contains(offset) {
                column.width = Self.clampedWidth(startWidths[offset] + delta)
                column.autoSizesWidth = false
            }
            defaultColumnWidth = Self.clampedWidth(startWidths[index] + delta)
        } else {
            columns[index].width = Self.clampedWidth(startWidths[index] + delta)
            columns[index].autoSizesWidth = false
        }
        layoutColumns()
    }

    /// 가장 긴 이름이 잘리지 않는 너비로 맞춘다.
    func fitWidth(of column: BrowserColumn) {
        column.autoSizesWidth = false
        column.width = Self.clampedWidth(neededWidth(of: column, sampleLimit: .max))
        layoutColumns()
    }

    /// 처음 읽은 컬럼의 너비를 내용에 맞춘다(`ColumnAutoWidth`). 기본 너비보다 좁히지는 않는다.
    func autoSize(_ column: BrowserColumn) {
        guard column.loadError == nil, !column.items.isEmpty else { return }
        let others = columns.lazy.filter { $0 !== column }.map(\.width).reduce(0, +)
        let preview = previewColumn == nil ? 0 : ColumnPreviewView.defaultWidth
        let room = scrollView.contentView.bounds.width - others - preview
        let width = ColumnAutoWidth.width(needed: neededWidth(of: column, sampleLimit: 5000),
                                          base: defaultColumnWidth, room: room,
                                          minimumWidth: Self.minColumnWidth, maximumWidth: Self.maxColumnWidth)
        guard abs(width - column.width) > 0.5 else { return }
        column.width = width
        layoutColumns()
        if column === columns.last { revealLastColumn() }
    }

    /// 가장 긴 이름(앞에서 `sampleLimit`개까지)이 잘리지 않는 컬럼 너비.
    private func neededWidth(of column: BrowserColumn, sampleLimit: Int) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: column.font]
        let widest = ColumnAutoWidth.widestCandidates(column.items.prefix(sampleLimit).map(\.name)).lazy
            .map { ($0 as NSString).size(withAttributes: attributes).width }.max() ?? 0
        // 테이블 inset 스타일의 좌우 여백, 세로 스크롤 막대, 손잡이 자리.
        let extra = ColumnCellView.chromeWidth + 20 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
        return ceil(widest) + extra + ColumnResizeHandle.width
    }

    static func clampedWidth(_ width: CGFloat) -> CGFloat {
        min(max(width, minColumnWidth), maxColumnWidth)
    }
}
