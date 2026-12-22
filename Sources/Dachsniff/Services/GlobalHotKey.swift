import Carbon.HIToolbox
import Foundation
import DachsniffCore

/// 전역 단축키 하나. 만들면 등록되고, `unregister()`하거나 해제되면 등록이 풀린다.
///
/// Carbon `RegisterEventHotKey`를 쓴다. 손쉬운 사용 권한이 필요 없고 앱이 뒤에 있어도 받는다.
/// 다른 앱이나 시스템이 이미 쓰는 조합이어도 등록은 성공하고, 누르면 둘 다 받거나 상대만 받는다.
/// 사용자가 고를 때 `isTaken`으로 미리 확인한다.
/// 핸들러는 항상 메인 스레드에서 부른다. 여러 개를 동시에 등록할 수 있다.
final class GlobalHotKey {
    enum RegistrationError: LocalizedError {
        case invalidCombination
        case alreadyInUse(KeyCombination)
        case failed(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidCombination:
                return "⌘, ⌥, ⌃ 중 하나와 함께 누르세요."
            case .alreadyInUse(let combination):
                return "다른 앱이나 시스템에서 이미 사용 중인 단축키입니다(\(combination.displayString))."
            case .failed(let status):
                return "단축키를 등록하지 못했습니다(오류 \(status))."
            }
        }
    }

    let combination: KeyCombination
    private let identifier: UInt32
    private var reference: EventHotKeyRef?

    /// 등록한다. 실패하면 던진다.
    init(_ combination: KeyCombination, handler: @escaping () -> Void) throws {
        guard combination.isValidGlobalHotKey else { throw RegistrationError.invalidCombination }
        try Dispatcher.installIfNeeded()
        self.combination = combination
        identifier = Dispatcher.nextIdentifier()
        var created: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combination.keyCode, combination.modifiers.rawValue,
            EventHotKeyID(signature: Dispatcher.signature, id: identifier),
            GetApplicationEventTarget(), 0, &created)
        guard status == noErr, let created else {
            Dispatcher.removeHandlerIfIdle()
            throw status == OSStatus(eventHotKeyExistsErr) ? RegistrationError.alreadyInUse(combination) : RegistrationError.failed(status)
        }
        reference = created
        Dispatcher.handlers[identifier] = handler
    }

    var isRegistered: Bool { reference != nil }

    /// 켜져 있는 시스템 단축키이거나 다른 앱이 독점 등록한 조합인지. 독점하지 않은 다른 앱의 등록은 알아낼 방법이 없다.
    static func isTaken(_ combination: KeyCombination) -> Bool {
        var list: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] {
            let used = keys.contains { key in
                key[kHISymbolicHotKeyEnabled as String] as? Bool == true
                    && key[kHISymbolicHotKeyCode as String] as? Int == Int(combination.keyCode)
                    && key[kHISymbolicHotKeyModifiers as String] as? Int == Int(combination.modifiers.rawValue)
            }
            if used { return true }
        }
        var probe: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combination.keyCode, combination.modifiers.rawValue,
            EventHotKeyID(signature: Dispatcher.signature, id: Dispatcher.nextIdentifier()),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &probe)
        if let probe { UnregisterEventHotKey(probe) }
        return status == OSStatus(eventHotKeyExistsErr)
    }

    /// 등록을 푼다. 여러 번 불러도 된다.
    func unregister() {
        guard let reference else { return }
        UnregisterEventHotKey(reference)
        self.reference = nil
        Dispatcher.handlers[identifier] = nil
        Dispatcher.removeHandlerIfIdle()
    }

    deinit { unregister() }

    // MARK: - 이벤트 전달

    /// 앱 전체에서 쓰는 Carbon 이벤트 핸들러 하나. 등록된 단축키가 없으면 떼어 낸다.
    private enum Dispatcher {
        static let signature: OSType = 0x4650_484B  // 'FPHK'
        static var handlers: [UInt32: () -> Void] = [:]
        private static var counter: UInt32 = 0
        private static var handlerRef: EventHandlerRef?

        static func nextIdentifier() -> UInt32 {
            counter += 1
            return counter
        }

        static func installIfNeeded() throws {
            guard handlerRef == nil else { return }
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                var id = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard result == noErr, id.signature == Dispatcher.signature else { return OSStatus(eventNotHandledErr) }
                // 앱 이벤트 대상은 메인 스레드에서 오지만, 계약을 지키기 위해 한 번 더 확인한다.
                if Thread.isMainThread {
                    Dispatcher.handlers[id.id]?()
                } else {
                    DispatchQueue.main.async { Dispatcher.handlers[id.id]?() }
                }
                return noErr
            }, 1, &spec, nil, &handlerRef)
            guard status == noErr else { throw RegistrationError.failed(status) }
        }

        static func removeHandlerIfIdle() {
            guard handlers.isEmpty, let ref = handlerRef else { return }
            RemoveEventHandler(ref)
            handlerRef = nil
        }
    }
}
