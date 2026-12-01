import Foundation

/// 진행률 창의 행 하나를 그리는 데 필요한 값. 큐와 무관한 평범한 값이라 가짜 데이터로 화면을 확인할 수 있다.
public struct OperationRowModel: Equatable {
    public enum BarMode: Equatable {
        case determinate(Double)
        /// `isAnimating`이 false면 멈춘 채 보인다(일시 정지·충돌 대기).
        case indeterminate(isAnimating: Bool)
    }

    /// 취소·일시 정지를 요청할 때 되돌려 받는 식별자. 큐에서 만든 행은 `FileOperationID`가 들어 있다.
    public let id: AnyHashable
    public let title: String
    public let state: FileOperationSnapshot.State
    public let progress: FileOperationProgress
    /// 돌고 있을 때만 의미가 있다.
    public let remainingSeconds: TimeInterval?

    public init(
        id: AnyHashable,
        title: String,
        state: FileOperationSnapshot.State,
        progress: FileOperationProgress,
        remainingSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.title = title
        self.state = state
        self.progress = progress
        self.remainingSeconds = remainingSeconds
    }

    public init(snapshot: FileOperationSnapshot, remainingSeconds: TimeInterval? = nil) {
        self.init(
            id: snapshot.id, title: snapshot.title, state: snapshot.state,
            progress: snapshot.progress, remainingSeconds: remainingSeconds
        )
    }

    // MARK: - 표시

    public var barMode: BarMode {
        if let fraction = progress.fractionCompleted { return .determinate(fraction) }
        // 시작하지도 않은 작업의 막대가 돌면 일하는 것처럼 보인다.
        if state == .pending { return .determinate(0) }
        return .indeterminate(isAnimating: state == .running || state == .cancelling)
    }

    /// 막대 아래 첫 줄. 예: "1.2GB / 3.4GB · 항목 12/40 · 약 3분 남음", "대기 중", "일시 정지됨 · 1.2GB / 3.4GB".
    public var detailText: String {
        let amounts = OperationProgressFormatter.amountsText(progress)
        switch state {
        case .pending:
            return "대기 중"
        case .waitingForConflict:
            return "충돌 확인 대기 중"
        case .cancelling:
            return "취소하는 중"
        case .paused:
            return amounts.isEmpty ? "일시 정지됨" : "일시 정지됨 · \(amounts)"
        case .running:
            var parts = amounts.isEmpty ? [] : [amounts]
            if let remainingSeconds { parts.append(OperationProgressFormatter.remainingText(remainingSeconds)) }
            return parts.isEmpty ? "준비하는 중" : parts.joined(separator: " · ")
        }
    }

    /// 막대 아래 둘째 줄: 지금 처리하는 항목 이름. 보여 줄 것이 없으면 nil.
    public var currentItemName: String? {
        switch state {
        case .running, .paused, .waitingForConflict:
            return progress.currentItem?.lastPathComponent
        case .pending, .cancelling:
            return nil
        }
    }

    public var isPaused: Bool { state == .paused }

    /// 큐는 도는 작업만 멈출 수 있다. 충돌 답을 기다리는 중과 취소 중에는 누를 수 없다.
    public var canTogglePause: Bool { state == .running || state == .paused }

    public var canCancel: Bool { state != .cancelling }
}
