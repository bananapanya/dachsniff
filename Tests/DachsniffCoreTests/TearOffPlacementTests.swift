import Foundation
import Testing
@testable import DachsniffCore

@Suite("TearOffPlacement")
struct TearOffPlacementTests {
    private let screen = WindowFrame(x: 0, y: 0, width: 1440, height: 875)

    @Test func anchorEndsUpUnderCursor() {
        let frame = TearOffPlacement.frame(
            width: 800, height: 500, cursorX: 600, cursorY: 600, anchorX: 300, anchorY: 480, visible: screen
        )
        #expect(frame == WindowFrame(x: 300, y: 120, width: 800, height: 500))
    }

    @Test func clampsIntoVisibleFrame() {
        let farRight = TearOffPlacement.frame(
            width: 800, height: 500, cursorX: 1430, cursorY: 870, anchorX: 100, anchorY: 480, visible: screen
        )
        #expect(farRight.x == 640)
        #expect(farRight.y == 375)
        let farLeft = TearOffPlacement.frame(
            width: 800, height: 500, cursorX: 5, cursorY: 10, anchorX: 300, anchorY: 480, visible: screen
        )
        #expect(farLeft.x == 0)
        #expect(farLeft.y == 0)
    }

    @Test func oversizedWindowKeepsTopLeftOnScreen() {
        let visible = WindowFrame(x: 100, y: 50, width: 600, height: 400)
        let frame = TearOffPlacement.frame(
            width: 800, height: 500, cursorX: 400, cursorY: 300, anchorX: 300, anchorY: 480, visible: visible
        )
        #expect(frame.x == 100)
        #expect(frame.y + frame.height == 450)
    }
}
