import Foundation

/// 휴지통에서 직접 되돌려 놓기(.restoreFromTrash)를 할 때 앱이 보낸 항목과 대조한다.
/// 실행 취소·복귀는 각 FileOperationRecord에 저장한 식별자를 별도로 확인한다.
final class FileIdentityLedger {
    static let shared = FileIdentityLedger()

    private let lock = NSLock()
    private var identities: [String: FileItemIdentity] = [:]
    private var order: [String] = []
    private let limit: Int

    init(limit: Int = 50_000) {
        self.limit = max(2, limit)
    }

    /// `effect`로 지금 `url`에 놓인 항목을 기억한다.
    func remember(_ effect: FileEffect, placedAt url: URL) {
        guard let identity = FileItemIdentity(url) else { return }
        let key = Self.key(effect)
        lock.lock()
        defer { lock.unlock() }
        if identities.updateValue(identity, forKey: key) == nil {
            order.append(key)
        }
        // 오래된 절반을 잊는다. 잊은 효과는 검사 없이 예전처럼 되돌린다.
        if order.count > limit {
            let dropped = order.count - limit / 2
            order.prefix(dropped).forEach { identities.removeValue(forKey: $0) }
            order.removeFirst(dropped)
        }
    }

    /// `url`에 지금 있는 항목이 `effect`로 놓은 그 항목인지. 기억이 없으면 true.
    func matches(_ effect: FileEffect, placedAt url: URL) -> Bool {
        lock.lock()
        let expected = identities[Self.key(effect)]
        lock.unlock()
        guard let expected else { return true }
        return FileItemIdentity(url) == expected
    }

    private static func key(_ effect: FileEffect) -> String {
        effect.comparisonKey.joined(separator: "\u{0}")
    }
}
