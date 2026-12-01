import Foundation

extension DispatchQoS {
    /// `QualityOfService`(스레드용)를 같은 등급의 디스패치 QoS로.
    init(_ quality: QualityOfService) {
        switch quality {
        case .userInteractive: self = .userInteractive
        case .userInitiated: self = .userInitiated
        case .utility: self = .utility
        case .background: self = .background
        default: self = .default
        }
    }
}
