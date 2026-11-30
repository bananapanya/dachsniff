import Foundation

/// 엔진이 놓은 항목(복사본·새 항목, 휴지통으로 보낸 항목, 휴지통에서 되돌려 놓은 항목)의 정체를 효과별로 기억한다.
/// 실행 취소는 그 자리에 지금 있는 항목이 엔진이 놓은 바로 그 항목일 때만 휴지통으로 보내거나 휴지통에서 꺼낸다.
/// 사용자가 복사본 자리에 다른 항목을 놓았거나, 휴지통을 비운 뒤 같은 휴지통 이름에 다른 항목이 들어온 경우
/// (휴지통은 다른 앱·프로세스와 함께 쓴다) 남의 항목을 치우거나 꺼내 오지 않기 위해서다.
///
/// 경로만이 아니라 효과 전체(원래 자리 + 휴지통 이름)로 기억한다. 휴지통 이름은 비운 뒤 다른 폴더의 같은 이름
/// 항목이 다시 차지하므로, 경로로만 기억하면 나중 효과가 앞 효과의 기억을 덮어 남의 항목을 제 것으로 알게 된다.
///
/// 기억은 이 프로세스 안에서만 유지된다(실행 취소 목록도 그렇다). 기억이 없는 효과는 예전처럼 검사하지 않는다.
/// 파일을 "안전하게 저장"하는 앱은 저장할 때 inode를 바꾸므로, 그렇게 편집된 복사본은 실행 취소가 치우지 않고
/// 실패로 알린다(사용자의 편집을 휴지통으로 보내지 않는 쪽이 안전하다).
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
