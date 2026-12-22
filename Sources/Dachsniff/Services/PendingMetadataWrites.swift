import Foundation

/// 정보 창과 태그 편집이 백그라운드에서 쓰는 속성. 앱을 종료할 때 끝나기를 기다린다.
enum PendingMetadataWrites {
    private static let group = DispatchGroup()

    static func run(on queue: DispatchQueue, _ work: @escaping () -> Void) {
        queue.async(group: group, execute: work)
    }

    /// 응답하지 않는 네트워크 볼륨이 종료를 막지 않게 `timeout`까지만 기다린다.
    static func wait(timeout: TimeInterval) {
        _ = group.wait(timeout: .now() + timeout)
    }
}
