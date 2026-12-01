import Foundation

/// 진행률 창을 언제 보이고 숨길지 정하는 순수한 시간 판단.
///
/// - 작업이 `showDelay` 넘게 이어져야 보인다(즉시 끝나는 작업이 창을 깜빡이지 않게).
/// - 작업이 모두 끝나도 `hideDelay` 동안은 남겨 둔다(끝나는 모습이 보이고, 곧바로 다음 작업이 오면 안 깜빡인다).
/// - 사용자가 창을 닫으면 지금 이어지는 작업 동안에는 다시 띄우지 않는다. 큐가 한 번 비어야 풀린다.
///
/// 시계를 직접 읽지 않는다. 호출하는 쪽이 `now`를 주고, 새 알림이 없어도 다시 물어볼 시점은 `nextEvaluation`이 알려 준다.
public struct ProgressWindowVisibility {
    public let showDelay: TimeInterval
    public let hideDelay: TimeInterval

    public private(set) var isVisible = false
    public private(set) var isBusy = false

    private var busySince: Date?
    private var idleSince: Date?
    private var isDismissed = false

    public init(showDelay: TimeInterval = 0.5, hideDelay: TimeInterval = 1.0) {
        self.showDelay = showDelay
        self.hideDelay = hideDelay
    }

    /// 큐 상태가 바뀌었거나 `nextEvaluation`이 지났을 때 부른다. 결과로 창이 보여야 하는지를 돌려준다.
    @discardableResult
    public mutating func update(isBusy: Bool, now: Date) -> Bool {
        self.isBusy = isBusy
        if isBusy {
            idleSince = nil
            if busySince == nil { busySince = now }
            if !isVisible, !isDismissed, let busySince, now.timeIntervalSince(busySince) >= showDelay {
                isVisible = true
            }
        } else {
            busySince = nil
            isDismissed = false
            if isVisible {
                if idleSince == nil { idleSince = now }
                if let idleSince, now.timeIntervalSince(idleSince) >= hideDelay {
                    isVisible = false
                    self.idleSince = nil
                }
            }
        }
        return isVisible
    }

    /// 사용자가 창을 닫았다.
    public mutating func dismiss() {
        isVisible = false
        isDismissed = isBusy
        idleSince = nil
    }

    /// 새 알림이 없어도 이 시간(초) 뒤에 `update`를 다시 불러야 한다. 기다릴 것이 없으면 nil.
    public func nextEvaluation(now: Date) -> TimeInterval? {
        if isBusy, !isVisible, !isDismissed, let busySince {
            return max(0, showDelay - now.timeIntervalSince(busySince))
        }
        if !isBusy, isVisible, let idleSince {
            return max(0, hideDelay - now.timeIntervalSince(idleSince))
        }
        return nil
    }
}
