import AppKit
import Testing
@testable import Dachsniff

/// 새 macOS SDK에서 바뀐 AppKit 기본값에 기대지 않는지 확인한다.
extension BrowsingUITests {
    /// macOS 26 SDK부터 시스템의 창 바탕색이 목록 바탕색과 같다. 그대로 쓰면 선택된 탭과 입력란이 보이지 않는다.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func defaultThemeKeepsSurfaceApartFromContent(appearance: NSAppearance.Name) throws {
        var difference: CGFloat = 0
        try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
            let isDark = appearance == .darkAqua
            let surface = ThemeManager.color(.surface, of: .system, isDark: isDark).usingColorSpace(.sRGB)
            let content = ThemeManager.color(.content, of: .system, isDark: isDark).usingColorSpace(.sRGB)
            difference = abs((surface?.redComponent ?? 0) - (content?.redComponent ?? 0))
        }
        #expect(difference > 0.04)
    }

    /// macOS 14 SDK부터 뷰가 그림을 자기 영역으로 자르지 않고 `dirtyRect`가 `bounds`보다 클 수 있다. 바탕을 `dirtyRect`로 칠하면 옆 칸을 덮는다.
    @Test
    func backgroundsPaintOnlyTheirOwnBounds() throws {
        for view in [PanelBackground(), ColumnStripView(), OperationProgressListView()] as [NSView] {
            view.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            view.draw(NSRect(x: 0, y: 0, width: 60, height: 60))
            NSGraphicsContext.restoreGraphicsState()
            // 비트맵의 y는 위에서부터 센다.
            #expect(bitmap.colorAt(x: 10, y: 50)?.alphaComponent == 1, "\(type(of: view)) 안쪽")
            #expect(bitmap.colorAt(x: 50, y: 50)?.alphaComponent == 0, "\(type(of: view)) 오른쪽")
            #expect(bitmap.colorAt(x: 10, y: 10)?.alphaComponent == 0, "\(type(of: view)) 위쪽")
        }
    }
}
