import Foundation

/// 앱을 다시 열어도 마지막 확인과 실패 횟수를 이어 간다. 직접 확인은 이 일정을 기다리지 않는다.
public struct UpdateSchedule {
    public static let interval: TimeInterval = 6 * 3600
    private static let retries: [TimeInterval] = [5 * 60, 15 * 60, 3600]

    private enum Key {
        static let lastCheck = "lastUpdateCheck"
        static let lastFailure = "lastUpdateFailure"
        static let failures = "updateFailureCount"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var lastCheck: Date? { defaults.object(forKey: Key.lastCheck) as? Date }
    public var lastFailure: Date? { defaults.object(forKey: Key.lastFailure) as? Date }
    private var failureCount: Int {
        min(max(0, defaults.integer(forKey: Key.failures)), Self.retries.count)
    }

    /// 시계를 되돌려 기록이 미래가 됐으면 바로 확인한다.
    public func delay(now: Date) -> TimeInterval {
        let interval: TimeInterval
        let date: Date
        if let lastFailure {
            interval = Self.retries[max(0, failureCount - 1)]
            date = lastFailure
        } else if let lastCheck {
            interval = Self.interval
            date = lastCheck
        } else {
            return 0
        }
        guard date <= now else { return 0 }
        return max(0, interval - now.timeIntervalSince(date))
    }

    /// 다운로드 도중 종료되거나 준비한 앱을 설치하지 못한 채 꺼지면 다음 실행 때 바로 이어서 확인한다.
    public func markPending() {
        defaults.removeObject(forKey: Key.lastCheck)
        defaults.removeObject(forKey: Key.lastFailure)
    }

    public func succeeded(at date: Date) {
        defaults.set(date, forKey: Key.lastCheck)
        defaults.removeObject(forKey: Key.lastFailure)
        defaults.removeObject(forKey: Key.failures)
    }

    public func failed(at date: Date) {
        defaults.set(min(failureCount + 1, Self.retries.count), forKey: Key.failures)
        defaults.set(date, forKey: Key.lastFailure)
    }
}
