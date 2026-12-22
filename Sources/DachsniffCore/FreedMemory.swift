import Foundation

/// 놓은 큰 메모리(색인의 배열 등)를 시스템에 돌려준다.
public enum FreedMemory {
    /// macOS의 할당기는 놓은 큰 블록을 다시 쓰려고 붙들고 있어, 색인을 놓아도 앱의 메모리 사용량이 700MB 그대로다.
    /// 돌려 달라는 요청(`malloc_zone_pressure_relief`)도 듣지 않는다(macOS 27에서 측정).
    /// 붙드는 수가 정해져 있으므로(64개) 그보다 많은 빈 블록을 잡았다 놓아 옛 블록을 밀어낸다. 손대지 않은 블록은 메모리를
    /// 쓰지 않는다. 십여 ms 걸리므로 백그라운드에서 부른다.
    public static func returnToSystem() {
        malloc_zone_pressure_relief(nil, 0)
        let blocks = (0..<128).map { _ in malloc(4 << 20) }
        blocks.forEach { free($0) }
    }
}
