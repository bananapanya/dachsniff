import Testing
@testable import DachsniffCore

@Suite struct ColumnFittingTests {
    private func fitted(_ width: Double, layout: ColumnLayout = .standard) -> [Double] {
        layout.fittedWidths(viewport: width, inset: 12, spacing: 8)
    }

    private func occupied(_ widths: [Double], count: Int) -> Double {
        let insets: Double = count == widths.count ? 24 : 12
        return widths.prefix(count).reduce(0, +) + Double(count) * 8 + insets
    }

    @Test func narrowPanesKeepCompleteLeadingColumnsAndScrollTheRest() {
        let left = fitted(330)
        #expect(left[0] >= 172)
        #expect(left[1] >= 96)
        #expect(occupied(left, count: 2) == 330)
        #expect(left[2] == ListColumn.size.defaultWidth)
        #expect(left[3] == ListColumn.kind.defaultWidth)

        let right = fitted(460)
        #expect(right[0] >= 172)
        #expect(right[1] >= 96)
        #expect(right[2] >= 84)
        #expect(occupied(right, count: 3) == 460)
        #expect(right[3] == ListColumn.kind.defaultWidth)
    }

    @Test func fullTableFitsWithoutScrollbar() {
        for width in [508.0, 640.0, 868.0, 1060.0] {
            let widths = fitted(width)
            #expect(occupied(widths, count: 4) == width)
            #expect(widths[0] >= 172)
            #expect(widths[1] >= 96)
        }
    }

    @Test func customWidthsAndOrderSurviveSplittingAndRestoring() {
        var layout = ColumnLayout.standard
        layout.toggle(.created)
        layout.move(.created, to: 1)
        layout.setWidth(500, for: .name)
        layout.setWidth(208, for: .created)
        layout.setWidth(75, for: .size)
        let before = layout
        let narrow = fitted(330, layout: layout)
        #expect(occupied(narrow, count: 2) == 330)
        #expect(narrow[2] == layout.width(of: .modified))
        #expect(narrow[3] == 75)
        #expect(fitted(1400, layout: layout) == before.entries.map(\.width))
        #expect(layout == before)
    }

    @Test func hiddenColumnsAndMinimumSize() {
        let layout = ColumnLayout(entries: [.init(.name)])
        #expect(fitted(0, layout: layout) == [ListColumn.name.defaultWidth])
        #expect(fitted(50, layout: layout) == [ListColumn.name.minWidth])
        #expect(fitted(300, layout: layout) == [268])
        #expect(fitted(250)[0] == 230)
    }
}
