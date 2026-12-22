import Foundation
import DachsniffCore

/// 설정 화면에서 단축키를 바꾼 결과.
enum HotKeyAssignmentResult: Equatable {
    case saved
    /// 쓸 수 없는 조합.
    case invalid
    /// 다른 동작이 이미 쓰는 조합.
    case conflict(HotKeyAction)
    /// 다른 앱이나 시스템이 쓰고 있어 등록하지 못했다. 설정은 바뀌지 않는다.
    case unavailable(String)
}

/// 동작별 전역 단축키를 설정(`HotKeySettingsStore`)에 맞춰 등록해 두는 곳.
///
/// 앱 시작 때 `setHandler`로 동작을 연결하고 `applyStoredCombinations()`를 한 번 부른다.
/// 설정 화면은 `assign`을 부른다. 새 조합을 먼저 등록해 보고 성공해야 저장하므로, 실패하면 기존 단축키가 그대로 남는다.
/// 메인 스레드에서 쓴다.
final class HotKeyController {
    private let store: HotKeySettingsStore
    private var handlers: [HotKeyAction: () -> Void] = [:]
    private var registered: [HotKeyAction: GlobalHotKey] = [:]

    init(store: HotKeySettingsStore) {
        self.store = store
    }

    /// 단축키를 눌렀을 때 할 일. 이미 등록된 단축키가 있으면 새 핸들러로 다시 등록한다.
    func setHandler(_ action: HotKeyAction, _ handler: @escaping () -> Void) {
        handlers[action] = handler
        if let combination = registered[action]?.combination {
            registered[action] = try? GlobalHotKey(combination, handler: handler)
        }
    }

    func combination(for action: HotKeyAction) -> KeyCombination? {
        store.combination(for: action)
    }

    /// 저장된 조합을 모두 등록한다. 등록하지 못한 동작과 이유를 돌려준다(저장값은 그대로 둔다).
    @discardableResult
    func applyStoredCombinations() -> [HotKeyAction: Error] {
        var failures: [HotKeyAction: Error] = [:]
        for action in HotKeyAction.allCases {
            registered[action] = nil
            guard let combination = store.combination(for: action), let handler = handlers[action] else { continue }
            do {
                registered[action] = try GlobalHotKey(combination, handler: handler)
            } catch {
                failures[action] = error
            }
        }
        return failures
    }

    /// 조합을 바꾼다. nil이면 끈다.
    func assign(_ combination: KeyCombination?, to action: HotKeyAction) -> HotKeyAssignmentResult {
        guard let combination else {
            store.assign(nil, to: action)
            registered[action] = nil
            return .saved
        }
        guard combination.isValidGlobalHotKey else { return .invalid }
        if let other = store.conflictingAction(for: combination, excluding: action) { return .conflict(other) }
        if registered[action]?.combination != combination {
            // 입력하는 동안 ⌘Q나 ⌘W를 누르면 모든 앱에서 그 단축키를 가로채게 된다.
            if combination.isAppMenuShortcut {
                return .unavailable("앱에서 흔히 쓰는 단축키입니다(\(combination.displayString)). ⌥, ⌃, ⇧ 중 하나를 함께 누르세요.")
            }
            if GlobalHotKey.isTaken(combination) {
                return .unavailable(GlobalHotKey.RegistrationError.alreadyInUse(combination).localizedDescription)
            }
        }
        var created: GlobalHotKey?
        if registered[action]?.combination == combination {
            created = registered[action]
        } else if let handler = handlers[action] {
            // 새 조합 등록에 실패하면 기존 단축키를 그대로 되살린다.
            let previous = registered[action]
            previous?.unregister()
            do {
                created = try GlobalHotKey(combination, handler: handler)
            } catch {
                registered[action] = previous.flatMap { try? GlobalHotKey($0.combination, handler: handler) }
                return .unavailable(error.localizedDescription)
            }
        }
        registered[action] = created
        return store.assign(combination, to: action) == .saved ? .saved : .invalid
    }

    /// 등록한 단축키를 모두 푼다(종료할 때).
    func unregisterAll() {
        registered.removeAll()
    }
}
