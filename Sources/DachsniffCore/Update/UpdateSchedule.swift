import Foundation

/// 업데이트를 언제 자동으로 확인할지.
public enum UpdateSchedule {
    public static let interval: TimeInterval = 24 * 3600

    /// 마지막 확인에서 하루가 지났는지. 확인한 적이 없거나 마지막 확인이 미래면(시계를 되돌림) 지난 것으로 본다.
    public static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck, lastCheck <= now else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }
}
