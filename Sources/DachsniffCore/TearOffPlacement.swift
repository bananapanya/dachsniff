import Foundation

/// 탭을 창 밖으로 끌어 떼어 낸 새 창(또는 탭이 하나뿐이라 통째로 옮기는 창)의 위치.
/// 좌표는 모두 AppKit 화면 좌표계(왼쪽 아래 원점)다.
public enum TearOffPlacement {
    /// 창 안의 `anchor`(창 왼쪽 아래 기준, 보통 잡은 탭 위의 점)가 `cursor` 아래에 오도록 창을 놓고,
    /// 화면의 보이는 영역(`visible`) 안으로 맞춘다. 창이 영역보다 크면 왼쪽 위를 맞춘다.
    public static func frame(
        width: Double,
        height: Double,
        cursorX: Double,
        cursorY: Double,
        anchorX: Double,
        anchorY: Double,
        visible: WindowFrame
    ) -> WindowFrame {
        let x = clamp(cursorX - anchorX, low: visible.x, high: visible.x + visible.width - width)
        // 위쪽(제목 줄 자리의 탭 막대)이 화면 밖으로 나가면 다시 잡을 수 없다. 넘치면 위를 맞춘다.
        let top = visible.y + visible.height
        let y = height > visible.height
            ? top - height
            : clamp(cursorY - anchorY, low: visible.y, high: top - height)
        return WindowFrame(x: x, y: y, width: width, height: height)
    }

    private static func clamp(_ value: Double, low: Double, high: Double) -> Double {
        guard high >= low else { return low }
        return min(max(value, low), high)
    }
}
