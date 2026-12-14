import Foundation

/// 작업 하나의 남은 시간을 평활화한 처리 속도로 추정한다.
///
/// 진행 알림은 불규칙하다(큰 파일은 조각 단위로만 오른다). 그래서 0.25초 이상 지난 표본만 쓰고, 속도는
/// 지수 이동 평균으로 섞는다. 멈춘(일시 정지·충돌 대기) 시간은 속도에 섞이지 않게 표본 이어붙기를 끊는다.
/// 처음 `warmUp`초 동안은 값이 흔들리므로 nil을 돌려준다. 잴 단위가 바뀌면(미리 세기가 끝나 바이트 기준이 된
/// 경우 등) 처음부터 다시 잰다.
public struct RemainingTimeEstimator {
    private enum Unit { case bytes, items }

    public let smoothing: Double
    public let warmUp: TimeInterval
    public let minimumSampleInterval: TimeInterval
    /// 이보다 오래 걸린다고 나오면 믿지 않는다.
    public let maximumEstimate: TimeInterval

    private var unit: Unit?
    private var lastDate: Date?
    private var lastCompleted: Double = 0
    private var rate: Double?
    private var observed: TimeInterval = 0

    public init(
        smoothing: Double = 0.15,
        warmUp: TimeInterval = 1.5,
        minimumSampleInterval: TimeInterval = 0.25,
        maximumEstimate: TimeInterval = 7 * 86_400
    ) {
        self.smoothing = smoothing
        self.warmUp = warmUp
        self.minimumSampleInterval = minimumSampleInterval
        self.maximumEstimate = maximumEstimate
    }

    /// 새 진행 상황을 알린다. 돌고 있지 않으면 다음 표본이 이전 표본과 이어지지 않는다.
    public mutating func record(_ progress: FileOperationProgress, state: FileOperationSnapshot.State, at date: Date) {
        guard state == .running, let measured = Self.measure(progress) else {
            lastDate = nil
            return
        }
        if measured.unit != unit {
            unit = measured.unit
            rate = nil
            observed = 0
            lastDate = nil
        }
        guard let previous = lastDate else {
            lastDate = date
            lastCompleted = measured.completed
            return
        }
        let elapsed = date.timeIntervalSince(previous)
        guard elapsed >= minimumSampleInterval else { return }
        let instant = max(0, measured.completed - lastCompleted) / elapsed
        rate = rate.map { smoothing * instant + (1 - smoothing) * $0 } ?? instant
        observed += elapsed
        lastDate = date
        lastCompleted = measured.completed
    }

    /// 일시 정지·확인 대기 중이나 표본이 모이기 전에는 전송 속도를 표시하지 않는다.
    public var bytesPerSecond: Int64? {
        guard unit == .bytes, lastDate != nil, observed >= warmUp, let rate,
              rate >= 1, rate < Double(Int64.max) else { return nil }
        return Int64(rate.rounded())
    }

    /// 남은 시간(초). 아직 모르면 nil.
    public func remaining(for progress: FileOperationProgress) -> TimeInterval? {
        guard let measured = Self.measure(progress), measured.unit == unit,
              observed >= warmUp, let rate, rate > 0 else { return nil }
        let seconds = max(0, measured.total - measured.completed) / rate
        return seconds <= maximumEstimate ? seconds : nil
    }

    /// 바이트를 알면 바이트로, 아니면 항목 수로 잰다. 둘 다 모르면 nil.
    private static func measure(_ progress: FileOperationProgress) -> (unit: Unit, completed: Double, total: Double)? {
        if let total = progress.totalBytes, total > 0 {
            return (.bytes, Double(progress.completedBytes), Double(total))
        }
        if let total = progress.totalItems, total > 0 {
            return (.items, Double(progress.completedItems), Double(total))
        }
        return nil
    }
}
