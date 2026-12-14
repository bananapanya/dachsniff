import Foundation
import DachsniffCore

/// 캐시들이 한 번만 시스템 메모리 압력 알림을 구독하고, 축소는 메인 큐에서 한다.
final class CachePressure {
    static let shared = CachePressure()
    let observers = ObserverList<Bool>()
    private let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)

    private init() {
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.observers.notify(self.source.data.contains(.critical))
        }
        source.resume()
    }
}
