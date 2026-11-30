import Foundation

/// 동작별 전역 단축키 설정. 저장 위치(UserDefaults)를 주입받는다.
///
/// 기본값은 없다(모두 꺼짐). 사용자가 정해야 등록된다. 깨진 값은 없는 것으로 본다.
/// 같은 조합을 두 동작에 줄 수 없다.
public final class HotKeySettingsStore {
    public enum AssignResult: Equatable {
        case saved
        /// 쓸 수 없는 조합(`KeyCombination.isValidGlobalHotKey`).
        case invalid
        /// 다른 동작이 이미 쓰는 조합. 저장하지 않았다.
        case conflict(HotKeyAction)
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(_ action: HotKeyAction) -> String { "hotKey.\(action.rawValue)" }

    public func combination(for action: HotKeyAction) -> KeyCombination? {
        guard let data = defaults.data(forKey: key(action)),
              let combination = try? JSONDecoder().decode(KeyCombination.self, from: data),
              combination.isValidGlobalHotKey else { return nil }
        return combination
    }

    /// 조합을 저장한다. nil이면 이 동작의 단축키를 끈다.
    @discardableResult
    public func assign(_ combination: KeyCombination?, to action: HotKeyAction) -> AssignResult {
        guard let combination else {
            defaults.removeObject(forKey: key(action))
            return .saved
        }
        guard combination.isValidGlobalHotKey else { return .invalid }
        if let other = conflictingAction(for: combination, excluding: action) { return .conflict(other) }
        guard let data = try? JSONEncoder().encode(combination) else { return .invalid }
        defaults.set(data, forKey: key(action))
        return .saved
    }

    public func conflictingAction(for combination: KeyCombination, excluding action: HotKeyAction) -> HotKeyAction? {
        HotKeyAction.allCases.first { $0 != action && self.combination(for: $0) == combination }
    }
}
